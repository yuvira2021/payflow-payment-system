package com.payflow.core.idempotency.domain;
import java.util.UUID;
import java.time.Instant;
public record IdempotencyRecord(UUID id, String scope, String idempotencyKey, String requestHash,
                         UUID paymentId, Integer responseStatus, String responseBody,
                         Instant createdAt, IdempotencyStatus status, Instant updatedAt) {}
