package com.payflow.core.inbox.domain;
import java.util.UUID;
import java.time.Instant;
public record InboxEvent(UUID id, String consumerName, UUID eventId, Instant processedAt) {}
