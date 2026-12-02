import { context, SpanKind, SpanStatusCode, trace } from '@opentelemetry/api';
import { W3CTraceContextPropagator } from '@opentelemetry/core';
import { OTLPLogExporter } from '@opentelemetry/exporter-logs-otlp-proto';
import { OTLPMetricExporter } from '@opentelemetry/exporter-metrics-otlp-proto';
import { OTLPTraceExporter } from '@opentelemetry/exporter-trace-otlp-proto';
import { resourceFromAttributes } from '@opentelemetry/resources';
import { BatchLogRecordProcessor, LoggerProvider } from '@opentelemetry/sdk-logs';
import { AggregationType, MeterProvider, PeriodicExportingMetricReader } from '@opentelemetry/sdk-metrics';
import { BatchSpanProcessor, TracerProvider } from '@opentelemetry/sdk-trace';
import { telemetryPath } from './constants/domain.js';

const requestDurationName = 'feedhanjum.browser.request.duration';
const telemetry = telemetryPath ? createTelemetry(telemetryPath) : undefined;

function createTelemetry(path) {
  const endpoint = new URL(path, window.location.origin).href;
  const instanceId = Array.from(crypto.getRandomValues(new Uint8Array(16)), (byte) =>
    byte.toString(16).padStart(2, '0')).join('');
  const resource = resourceFromAttributes({
    'service.name': 'feedhanjum-frontend',
    'service.instance.id': instanceId,
  });
  const traces = new TracerProvider({
    resource,
    spanProcessors: [new BatchSpanProcessor({
      exporter: new OTLPTraceExporter({ url: `${endpoint}/v1/traces` }),
    })],
  });
  const logs = new LoggerProvider({
    resource,
    processors: [new BatchLogRecordProcessor({
      exporter: new OTLPLogExporter({ url: `${endpoint}/v1/logs` }),
    })],
  });
  const metrics = new MeterProvider({
    resource,
    views: [{
      instrumentName: requestDurationName,
      aggregation: {
        type: AggregationType.EXPLICIT_BUCKET_HISTOGRAM,
        options: { boundaries: [0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10] },
      },
    }],
    readers: [new PeriodicExportingMetricReader({
      exporter: new OTLPMetricExporter({ url: `${endpoint}/v1/metrics` }),
      exportIntervalMillis: 15_000,
    })],
  });
  const logger = logs.getLogger('feedhanjum');
  const tracer = traces.getTracer('feedhanjum');
  const duration = metrics.getMeter('feedhanjum').createHistogram(requestDurationName, {
    unit: 's',
    description: 'Time spent waiting for an API response in the browser',
  });

  window.addEventListener('error', () => logger.emit({ severityNumber: 17, severityText: 'ERROR', body: 'Browser error' }));
  window.addEventListener('unhandledrejection', () =>
    logger.emit({ severityNumber: 17, severityText: 'ERROR', body: 'Unhandled browser rejection' }));
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') {
      void Promise.allSettled([traces.forceFlush(), logs.forceFlush(), metrics.forceFlush()]);
    }
  });

  return { logger, tracer, duration, propagator: new W3CTraceContextPropagator() };
}

export async function fetchApi(url, options) {
  if (!telemetry || new URL(url, window.location.href).origin !== window.location.origin) {
    return fetch(url, options);
  }
  const { logger, tracer, duration, propagator } = telemetry;
  const attributes = { 'http.request.method': options.method };
  const span = tracer.startSpan(`${options.method} API`, { kind: SpanKind.CLIENT, attributes });
  const spanContext = trace.setSpan(context.active(), span);
  const headers = new Headers(options.headers);
  propagator.inject(spanContext, headers, { set: (carrier, name, value) => carrier.set(name, value) });
  const start = performance.now();
  try {
    const response = await fetch(url, { ...options, headers });
    attributes['http.response.status_code'] = response.status;
    if (response.status >= 400) span.setStatus({ code: SpanStatusCode.ERROR });
    if (response.status >= 500) {
      logger.emit({ context: spanContext, severityNumber: 17, severityText: 'ERROR', body: 'API server error', attributes });
    }
    return response;
  } catch (error) {
    attributes['error.type'] = 'network';
    span.setStatus({ code: SpanStatusCode.ERROR });
    logger.emit({ context: spanContext, severityNumber: 17, severityText: 'ERROR', body: 'API connection failed', attributes });
    throw error;
  } finally {
    duration.record((performance.now() - start) / 1000, attributes);
    span.setAttributes(attributes);
    span.end();
  }
}
