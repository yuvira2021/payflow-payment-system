package com.payflow.core.audit.domain;
import java.util.UUID;
import java.time.Instant;
public record AuditLog(UUID id, UUID actorId, String action, String entityType, UUID entityId,
                String correlationId, String metadata, Instant createdAt) {}
