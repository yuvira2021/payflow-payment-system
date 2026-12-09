package com.payflow.core.user.domain;
import java.util.UUID;
import java.time.Instant;
public record User(UUID id, String email, String passwordHash, UserRole role,
            UserStatus status, Instant createdAt) {}
