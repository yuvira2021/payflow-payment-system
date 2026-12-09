package com.payflow.core.common.config;
import org.springframework.boot.context.properties.ConfigurationProperties; @ConfigurationProperties("payflow") public record PayflowProperties(int lockTimeoutMs) {}
