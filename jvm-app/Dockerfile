FROM eclipse-temurin:21-jre-alpine
WORKDIR /app
COPY otel-agent.jar /app/otel-agent.jar
COPY target/jvm-load-app-1.0.0.jar /app/app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-javaagent:/app/otel-agent.jar", "-Xms256m", "-Xmx512m", "-XX:+UseG1GC", "-XX:+UseContainerSupport", "-jar", "/app/app.jar"]