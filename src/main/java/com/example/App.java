package com.example;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import java.time.Instant;
import java.util.Map;

/**
 * Entry point for the demo application.
 *
 * <p>Exposes two endpoints:
 * <ul>
 *   <li>{@code GET /}       — welcome message with build info</li>
 *   <li>{@code GET /health} — simple liveness probe used by Ansible health-check task</li>
 * </ul>
 *
 * Spring Boot Actuator also exposes {@code /actuator/health} automatically.
 */
@SpringBootApplication
@RestController
public class App {

    public static void main(String[] args) {
        SpringApplication.run(App.class, args);
    }

    /** Root endpoint — quick sanity check that the app is responding. */
    @GetMapping("/")
    public Map<String, Object> index() {
        return Map.of(
            "application", "Enterprise CI/CD Demo App",
            "status",      "running",
            "timestamp",   Instant.now().toString()
        );
    }

    /**
     * Liveness probe.
     *
     * <p>The Ansible role's {@code uri} health-check task polls this endpoint
     * (HTTP 200 = healthy) before declaring a deploy successful.
     */
    @GetMapping("/health")
    public Map<String, String> health() {
        return Map.of("status", "UP");
    }

}
