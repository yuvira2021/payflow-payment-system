package com.payflow.core.ledger.domain;
import java.util.UUID;
import java.time.Instant;
public record LedgerTransaction(UUID id, UUID paymentId, LedgerTransactionType transactionType,
                         LedgerTransactionStatus status, Instant createdAt) {}
