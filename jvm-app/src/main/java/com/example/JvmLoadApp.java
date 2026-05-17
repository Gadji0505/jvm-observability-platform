package com.example;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.web.bind.annotation.*;
import java.util.*;

@SpringBootApplication
@RestController
public class JvmLoadApp {

    private static final List<byte[]> LEAK_BUFFER = new ArrayList<>();
    private static volatile boolean leakEnabled = false;

    public static void main(String[] args) {
        SpringApplication.run(JvmLoadApp.class, args);
    }

    @GetMapping("/process")
    public Map<String, Object> process(
            @RequestParam(defaultValue = "1000") int items) {
        List<String> data = new ArrayList<>();
        for (int i = 0; i < items; i++) {
            data.add(UUID.randomUUID().toString().repeat(4));
        }
        long result = data.stream().mapToLong(String::length).sum();
        if (leakEnabled) {
            LEAK_BUFFER.add(new byte[64 * 1024]);
        }
        return Map.of("result", result, "items", items, "leak", leakEnabled);
    }

    @PostMapping("/admin/leak")
    public Map<String, Object> toggleLeak(@RequestParam boolean enable) {
        leakEnabled = enable;
        if (!enable) { LEAK_BUFFER.clear(); }
        return Map.of("leakEnabled", leakEnabled, "bufferSize", LEAK_BUFFER.size());
    }

    @GetMapping("/health")
    public Map<String, String> health() {
        return Map.of("status", "UP");
    }
}