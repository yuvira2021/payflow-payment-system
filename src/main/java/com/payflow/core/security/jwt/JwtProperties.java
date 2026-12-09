package com.payflow.core.security.jwt;
import org.springframework.boot.context.properties.ConfigurationProperties; @ConfigurationProperties("payflow.jwt") public record JwtProperties(String secret,String issuer,String audience) {}
