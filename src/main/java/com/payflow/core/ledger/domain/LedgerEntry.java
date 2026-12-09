package com.payflow.core.ledger.domain;
import java.util.UUID;
import java.time.Instant;
public record LedgerEntry(UUID id, UUID ledgerTransactionId, UUID accountId, EntryType entryType,
                   long amountMinor, String currency, Instant createdAt) {}
