package com.payflow.core.account.domain;
import java.util.UUID;
import java.time.Instant;
public record Account(UUID id, UUID userId, String accountNumber, String currency,
               long balanceMinor, AccountStatus status, long version, Instant createdAt) {}
