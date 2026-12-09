package com.payflow.core.reconciliation.domain;
import java.util.UUID;
import java.time.Instant;
public record ReconciliationRecord(UUID id, UUID accountId, long expectedBalanceMinor,
                            long actualBalanceMinor, long differenceMinor,
                            ReconciliationStatus status, Instant checkedAt, Instant resolvedAt) {}
