FROM eclipse-temurin:27-jdk AS build
WORKDIR /src
COPY gradlew build.gradle settings.gradle ./
COPY gradle ./gradle
COPY src ./src
RUN sh gradlew --no-daemon bootJar copyOtelAgent && cp build/libs/*.jar /app.jar

FROM eclipse-temurin:27-jre
WORKDIR /app
COPY --from=build /app.jar /app/app.jar
COPY --from=build /src/build/otel/opentelemetry-javaagent.jar /app/opentelemetry-javaagent.jar
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
