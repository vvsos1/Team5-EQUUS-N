const env = import.meta.env ?? {};
const runtime = globalThis.feedhanjumConfig ?? {};
const configuredFrontendUrl = runtime.frontendUrl ?? env.VITE_FRONTEND_URL;

export const backendUrl = runtime.backendUrl ?? env.VITE_BACKEND_URL ?? "https://api.feedhanjum.link";
export const frontendUrl = configuredFrontendUrl === ""
  ? globalThis.location.origin
  : configuredFrontendUrl ?? "https://feedhanjum.link";
export const telemetryPath = runtime.telemetryPath ?? env.VITE_OTLP_PATH;
