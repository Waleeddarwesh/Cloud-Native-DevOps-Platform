package com.ivolve.api;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.boot.test.web.server.LocalServerPort;

import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class IvolveApiApplicationTests {

    @LocalServerPort
    private int port;

    @Autowired
    private TestRestTemplate restTemplate;

    @Test
    void contextLoads() {
    }

    @Test
    void rootReportsServiceIdentity() {
        String body = restTemplate.getForObject("http://localhost:" + port + "/", String.class);
        assertThat(body).contains("ivolve-api");
    }

    @Test
    void livenessProbeIsUp() {
        String body = restTemplate.getForObject(
                "http://localhost:" + port + "/actuator/health/liveness", String.class);
        assertThat(body).contains("UP");
    }
}
