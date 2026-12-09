package com.payflow.core.outbox.domain;
import java.util.UUID;
import java.time.Instant;
public record OutboxEvent(UUID id, String aggregateType, UUID aggregateId, String eventType,
                   int eventVersion, String payload, Instant createdAt, Instant publishedAt,
                   int attempts, Instant lockedUntil, String lastError) {}
