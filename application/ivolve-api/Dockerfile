# syntax=docker/dockerfile:1.7
# ---------- Stage 1: build ----------
FROM maven:3.9.8-eclipse-temurin-17 AS builder
WORKDIR /workspace

# Dependency layer is cached independently of source changes.
COPY pom.xml .
RUN mvn -B -q dependency:go-offline

COPY src ./src
RUN mvn -B clean package -DskipTests

# ---------- Stage 2: runtime ----------
FROM eclipse-temurin:17-jre-alpine

# Never run as root: satisfies the restricted Pod Security Standard.
RUN addgroup -S ivolve && adduser -S -G ivolve ivolve
WORKDIR /app

COPY --from=builder --chown=ivolve:ivolve /workspace/target/ivolve-api.jar app.jar

USER ivolve
EXPOSE 8080

ENV JAVA_OPTS="-XX:MaxRAMPercentage=75.0 -XX:+UseG1GC -Djava.security.egd=file:/dev/./urandom"

ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar app.jar"]
