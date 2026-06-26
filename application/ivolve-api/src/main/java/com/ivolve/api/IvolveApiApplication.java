package com.ivolve.api;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.Map;

/**
 * iVolve Platform API.
 *
 * Deliberately dependency-light: the service exists to exercise the delivery
 * pipeline end to end (build -> scan -> image -> GitOps -> rolling update),
 * so its runtime surface is a version endpoint plus Actuator probes.
 */
@SpringBootApplication
@RestController
public class IvolveApiApplication {

    public static void main(String[] args) {
        SpringApplication.run(IvolveApiApplication.class, args);
    }

    @GetMapping("/")
    public Map<String, String> root() {
        return Map.of(
                "service", "ivolve-api",
                "version", System.getenv().getOrDefault("APP_VERSION", "dev"),
                "commit", System.getenv().getOrDefault("GIT_COMMIT", "unknown"),
                "environment", System.getenv().getOrDefault("APP_ENV", "local")
        );
    }

    @GetMapping("/api/v1/status")
    public Map<String, Object> status() {
        return Map.of("status", "UP", "uptimeMillis", System.currentTimeMillis());
    }
}
