package com.payflow.core.payment.domain;
import java.util.UUID;
import java.time.Instant;
public record Payment(UUID id, String reference, UUID senderAccountId, UUID receiverAccountId,
               long amountMinor, String currency, PaymentStatus status, String failureCode,
               UUID reversesPaymentId, Instant createdAt, Instant updatedAt) {}
