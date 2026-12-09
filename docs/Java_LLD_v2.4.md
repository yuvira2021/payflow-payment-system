# PayFlow — Java Low-Level Design v2.4

**Module:** payflow-core  
**Baseline:** SRS & HLD v1.1; Database Schema & Flyway Migrations v1.1  
**Stack:** Java 21, Spring Boot 3.5.7, Spring JDBC, PostgreSQL 16, Flyway, Spring Security, Testcontainers  
**Status:** corrected implementation design and reference snippets; not a complete compiled source pack.

## 1. Scope and source of truth

Retain the modular monolith financial core and supporting microservices. Wallet transfers and simulated funding only; no real payment rails. PostgreSQL is authoritative; Kafka is asynchronous; Redis is never authoritative for balances. Use one ACID transaction for financial writes, ledger, audit, outbox and idempotency. Reversals are new compensating payments. No new tables are proposed.

Inputs: `payflow_core_complete_implementation_source_pack.md` (v2.3), `PayFlow_Database_Schema_Flyway_v1.1.md` (five consolidated migrations), existing HLD v1.1. The SQL contract below follows the inspected v1.1 migration document. Runtime validation remains pending.

## 2. Correction register

| ID | Old implementation | Required correction | Priority |
|---|---|---|---|
| J01 | Old V1–V6 migrations | Use canonical V1–V5 on a fresh schema | P0 |
| J02 | owner_user_id, account_type, updated_at | user_id, account_number, version, created_at | P0 |
| J03 | Missing account_number | Generate unique number, max 40 | P0 |
| J04 | Payment description | Remove from DTO, SQL and fingerprint | P0 |
| J05 | Direct SUCCEEDED insert | INITIATED → PROCESSING → SUCCEEDED | P0 |
| J06 | Ledger reference_id | Remove; use payment_id and status | P0 |
| J07 | TRANSFER, REVERSAL | PAYMENT_TRANSFER, PAYMENT_REVERSAL | P0 |
| J08 | completed_at | updated_at | P0 |
| J09 | No idempotency status | IN_PROGRESS, COMPLETED, FAILED | P0 |
| J10 | Key length 255 | Maximum 150 | P0 |
| J11 | actor_user_id | actor_id | P0 |
| J12 | Missing correlation_id | Propagate trace ID, max 100 | P1 |
| J13 | X-Demo-User-Id | Verified JWT and service authorization | P0 |
| J14 | Non-idempotent funding | Same atomic reservation/replay mechanism | P0 |
| J15 | Missing risk limits | Synchronous concurrency-safe checks | P0 |
| J16 | Missing reversal | New linked compensating payment | P1 |
| J17 | TRUNCATE test cleanup | Isolated fixtures or disposable databases | P0 |
| J18 | Invalid treasury fixture | SYSTEM user owns reserved account | P0 |
| J19 | Sequential duplicate test only | Concurrent same-key test | P0 |
| J20 | USD enabled | INR initially | P1 |

## 3. Project foundation

```text
payflow-core/
  pom.xml
  compose.yaml
  .github/workflows/ci.yml
  src/main/java/com/payflow/core/
    PayflowApplication.java
    common/{config,dto,exception,filter,util}/
    security/{config,jwt,principal}/
    user/{domain,dto,repository,service,controller}/
    account/{domain,dto,repository,service,controller}/
    payment/{domain,dto,repository,service,controller}/
    ledger/{domain,repository,service}/
    idempotency/{domain,repository,service}/
    outbox/{domain,repository}/
    inbox/{domain,repository}/
    audit/{domain,repository}/
    risk/{domain,service}/
    reconciliation/{domain,repository,service}/
  src/main/resources/
    application.yml
    db/migration/
      V1__create_identity_and_accounts.sql
      V2__create_payments_and_ledger.sql
      V3__create_idempotency_outbox_and_inbox.sql
      V4__create_audit_and_reconciliation.sql
      V5__enforce_financial_integrity.sql
  src/test/java/com/payflow/core/{unit,integration,concurrency,security}/
```

Use Spring Boot parent 3.5.7, Java release 21, Boot Maven plugin and managed dependencies. Maven dependencies:

| Group | Artifacts |
|---|---|
| org.springframework.boot | spring-boot-starter-web, spring-boot-starter-jdbc, spring-boot-starter-validation, spring-boot-starter-security, spring-boot-starter-oauth2-resource-server, spring-boot-starter-actuator |
| org.postgresql | postgresql (runtime) |
| org.flywaydb | flyway-core, flyway-database-postgresql |
| io.micrometer | micrometer-registry-prometheus |
| org.springframework.boot | spring-boot-starter-test (test) |
| org.springframework.security | spring-security-test (test) |
| org.testcontainers | postgresql, junit-jupiter (test; Boot-managed 1.x coordinates) |

```yaml
spring:
  application:
    name: payflow-core
  datasource:
    url: ${DB_URL:jdbc:postgresql://localhost:5433/payflow_core_v2}
    username: ${DB_USERNAME:payflow}
    password: ${DB_PASSWORD}
    hikari:
      maximum-pool-size: 10
  flyway:
    enabled: true
    locations: classpath:db/migration
    baseline-on-migrate: false
    validate-on-migrate: true
    clean-disabled: true
  jackson:
    deserialization:
      fail-on-unknown-properties: true
management:
  endpoints:
    web:
      exposure:
        include: health,info,prometheus
payflow:
  supported-currencies: [INR]
  lock-timeout-ms: 2000
```

Use separate migration owner and runtime credentials in deployed environments. Configure Flyway credentials independently; runtime role must not own tables or have DDL/TRUNCATE privileges. Existing empty tables are not an empty schema: use a new database or explicitly authorized disposable schema reset. Never replace applied migrations. CI runs `mvn -B verify` with Java 21 and Docker available.

## 4. Domain model contract

Use Java records with UUID, long for minor units, Instant for timestamptz, nullable boxed types where required. Each record lives in its module's domain package; imports and package declarations omitted in this compact listing. JSONB is represented as serialized JSON String at persistence boundary. Never expose password hashes or internal persistence records directly in API responses.

```java
record User(UUID id, String email, String passwordHash, UserRole role,
            UserStatus status, Instant createdAt) {}
record Account(UUID id, UUID userId, String accountNumber, String currency,
               long balanceMinor, AccountStatus status, long version, Instant createdAt) {}
record Payment(UUID id, String reference, UUID senderAccountId, UUID receiverAccountId,
               long amountMinor, String currency, PaymentStatus status, String failureCode,
               UUID reversesPaymentId, Instant createdAt, Instant updatedAt) {}
record LedgerTransaction(UUID id, UUID paymentId, LedgerTransactionType transactionType,
                         LedgerTransactionStatus status, Instant createdAt) {}
record LedgerEntry(UUID id, UUID ledgerTransactionId, UUID accountId, EntryType entryType,
                   long amountMinor, String currency, Instant createdAt) {}
record IdempotencyRecord(UUID id, String scope, String idempotencyKey, String requestHash,
                         UUID paymentId, Integer responseStatus, String responseBody,
                         Instant createdAt, IdempotencyStatus status, Instant updatedAt) {}
record OutboxEvent(UUID id, String aggregateType, UUID aggregateId, String eventType,
                   int eventVersion, String payload, Instant createdAt, Instant publishedAt,
                   int attempts, Instant lockedUntil, String lastError) {}
record InboxEvent(UUID id, String consumerName, UUID eventId, Instant processedAt) {}
record AuditLog(UUID id, UUID actorId, String action, String entityType, UUID entityId,
                String correlationId, String metadata, Instant createdAt) {}
record ReconciliationRecord(UUID id, UUID accountId, long expectedBalanceMinor,
                            long actualBalanceMinor, long differenceMinor,
                            ReconciliationStatus status, Instant checkedAt, Instant resolvedAt) {}
```

```java
enum UserRole { CUSTOMER, ADMIN, SYSTEM }
enum UserStatus { ACTIVE, SUSPENDED, CLOSED }
enum AccountStatus { ACTIVE, SUSPENDED, CLOSED }
enum PaymentStatus { INITIATED, PROCESSING, SUCCEEDED, FAILED, CANCELLED, REVERSED }
enum LedgerTransactionType { OPENING_BALANCE, PAYMENT_TRANSFER, PAYMENT_REVERSAL }
enum LedgerTransactionStatus { POSTED, VOIDED }
enum EntryType { DEBIT, CREDIT }
enum IdempotencyStatus { IN_PROGRESS, COMPLETED, FAILED }
enum ReconciliationStatus { MATCHED, MISMATCH, UNDER_REVIEW, RESOLVED }
```

REVERSED and VOIDED are retained for schema compatibility but not used to mutate posted history. Row mappers use explicit column names, `getObject(name, UUID.class)`, `getObject(name, OffsetDateTime.class).toInstant()` with null handling, and enum `valueOf`. Trim fixed-width currency fields.

## 5. Repository contracts and reference SQL

Use JdbcTemplate with bound parameters. Check every expected single-row write; throw an unchecked integrity exception on unexpected count. All financial repository calls join the same transaction. No REQUIRES_NEW for financial writes.

### UserRepository

- create customer with normalized unique email and BCrypt hash; never accept role from registration request.
- findById, findByEmail, lockById, updateStatus with authorization.
- Lock relevant user rows in database UUID order before account rows; all status-changing and financial paths must follow the same lock hierarchy.

```sql
SELECT id,email,password_hash,role,status,created_at FROM users WHERE id = ? FOR UPDATE;
```

### AccountRepository

```sql
INSERT INTO accounts(id,user_id,account_number,currency,balance_minor,status)
VALUES (?,?,?, ?,0,'ACTIVE');
SELECT id,user_id,account_number,currency,balance_minor,status,version,created_at
FROM accounts WHERE id IN (?,?) ORDER BY id FOR UPDATE;
UPDATE accounts SET balance_minor=balance_minor-?, version=version+1
WHERE id=? AND status='ACTIVE' AND balance_minor>=? AND version<9223372036854775807;
UPDATE accounts SET balance_minor=balance_minor+?, version=version+1
WHERE id=? AND status='ACTIVE' AND balance_minor<=? AND version<9223372036854775807;
```

For credit bind `Long.MAX_VALUE - amount` as the last parameter. Validate amount > 0 before either update. Read accounts by id or user_id; generate account number `PF-` + UUID (39 chars). Treasury lookup uses reserved account number and verifies owner role SYSTEM, currency and status. No nullable owner or account_type column.

### PaymentRepository

```sql
INSERT INTO payments(id,reference,sender_account_id,receiver_account_id,amount_minor,currency,status,reverses_payment_id)
VALUES (?,?,?,?,?,?,'INITIATED',?);
UPDATE payments SET status=?,failure_code=?,updated_at=now() WHERE id=? AND status=?;
SELECT * FROM payments WHERE id=?;
SELECT * FROM payments WHERE reverses_payment_id=?;
```

Reference `PF-` + UUID fits varchar(60). History queries must enforce participant ownership, stable ordering `(created_at,id)` and bounded pagination. For reversal lock original payment after user/account locks, then recheck eligibility. All reversal paths use same order. Never modify original payment to REVERSED. V5 guards UPDATE transitions but does not forbid direct terminal INSERT or other field updates; restrict repository methods and runtime grants, and test this boundary.

### LedgerRepository / LedgerService

```sql
INSERT INTO ledger_transactions(id,payment_id,transaction_type,status) VALUES (?,?,?,'POSTED');
INSERT INTO ledger_entries(id,ledger_transaction_id,account_id,entry_type,amount_minor,currency)
VALUES (?,?,?,?,?,?);
```

Expose only `postBalancedTransfer(paymentId, source, destination, amount, currency, type)` to financial services. Validate distinct accounts, positive amount, matching currencies and permitted type; insert header and exactly two lines in the same transaction. Convention: DEBIT decreases wallet projection; CREDIT increases it. V5 does not enforce cross-row balancing or prevent late INSERT into an existing header; restrict write paths and reconcile. No update/delete/truncate methods.

### IdempotencyRepository

```sql
INSERT INTO idempotency_records(id,scope,idempotency_key,request_hash,status)
VALUES (?,?,?,?,'IN_PROGRESS') ON CONFLICT(scope,idempotency_key) DO NOTHING;
SELECT * FROM idempotency_records WHERE scope=? AND idempotency_key=?;
UPDATE idempotency_records SET payment_id=?,response_status=?,response_body=CAST(? AS jsonb),
 status=?,updated_at=now() WHERE scope=? AND idempotency_key=? AND status='IN_PROGRESS';
```

Terminal status COMPLETED or FAILED; application requires non-null valid HTTP status and non-null JSON object for both (V5 only enforces COMPLETED). Store canonical response including error code. Scope = authenticated UUID + stable operation name, max 120. Key max 150; treat key as opaque and reject blank or surrounding whitespace. SHA-256 over fixed-order canonical fields, including operation-specific target ID, amount and normalized currency. No description. Read committed isolation: duplicate INSERT may wait for competing transaction; subsequent SELECT sees committed result. Same hash replays stored HTTP status/body; mismatch 409. Lock timeout 503 with Retry-After. Unexpected committed IN_PROGRESS: 409 and integrity alert, never take over automatically. Technical rollback removes reservation; retry same key after ambiguous commit.

### OutboxRepository

```sql
INSERT INTO outbox_events(id,aggregate_type,aggregate_id,event_type,event_version,payload)
VALUES (?,?,?,?,?,CAST(? AS jsonb));
```

Persist event ID, aggregate ID, version, timestamp and payload. Later publisher uses short claim transaction with FOR UPDATE SKIP LOCKED, attempts increment, locked_until lease, Kafka acknowledgement then conditional mark-published. Use attempts as fencing generation and stable event ID. Duplicate publication possible; never claim exactly-once. No network call in financial transaction.

### InboxRepository

```sql
INSERT INTO inbox_events(id,consumer_name,event_id) VALUES (?,?,?)
ON CONFLICT(consumer_name,event_id) DO NOTHING;
```

Consumer deduplication and local side effects must commit together before acknowledging Kafka. External side effects need their own idempotency mechanism. Each supporting service must own its local inbox when separated.

### AuditRepository

```sql
INSERT INTO audit_logs(id,actor_id,action,entity_type,entity_id,correlation_id,metadata)
VALUES (?,?,?,?,?,?,CAST(? AS jsonb));
```

Metadata non-null JSON object; serialize using ObjectMapper, not string concatenation. Never log secrets. Successful financial audit is atomic; denied access and technical failure logging are separate operational concerns.

### ReconciliationRepository

```sql
INSERT INTO reconciliation_records(id,account_id,expected_balance_minor,actual_balance_minor,difference_minor,status)
VALUES (?,?,?,?,?,?);
UPDATE reconciliation_records SET status='RESOLVED',resolved_at=now()
WHERE id=? AND status IN ('MISMATCH','UNDER_REVIEW');
```

Resolve only after authorized investigation; never alter ledger to hide a discrepancy. Use consistent snapshot and numeric arithmetic for sums; detect overflow before storing bigint differences.

## 6. API and security contract

| Method | Route | Authorization |
|---|---|---|
| POST | /api/v1/auth/register | Public; CUSTOMER only |
| POST | /api/v1/auth/login | Active CUSTOMER or ADMIN |
| POST | /api/v1/accounts | Active CUSTOMER |
| GET | /api/v1/accounts | Own accounts |
| GET | /api/v1/accounts/{id} | Owner or authorized admin |
| POST | /api/v1/accounts/{id}/topup | ADMIN; idempotency required |
| POST | /api/v1/payments | CUSTOMER; idempotency required |
| GET | /api/v1/payments/{id} | Participant or authorized admin |
| GET | /api/v1/payments | Authorized history |
| POST | /api/v1/payments/{id}/reverse | ADMIN; idempotency required |

JWT resource server validates signature, issuer, audience, expiry and UUID subject. Login uses BCrypt password verification, issues short-lived signed JWT, and rejects SYSTEM and inactive users. Keep signing keys outside source control. Use stateless bearer authentication, disable CSRF only for bearer-only API, configure explicit CORS policy, deny unmatched routes. Recheck current user status and role in service; JWT role alone can be stale. Registration/login rate limits and secret-safe logging required. No demo identity header.

```java
public record CreatePaymentRequest(
    @NotNull UUID sourceAccountId,
    @NotNull UUID destinationAccountId,
    @NotNull @Positive Long amountMinor,
    @NotBlank @Pattern(regexp="^[A-Z]{3}$") String currency
) {}
public record PaymentResponse(UUID paymentId, PaymentStatus status,
    Long amountMinor, String currency, String code, String message) {}
public record PaymentResult(int httpStatus, PaymentResponse response, boolean replayed) {}
```

Top-up request: amountMinor and currency. Account creation: currency only. Account response: id, accountNumber, userId, currency, balanceMinor, status, version. Do not accept userId, balance, role or status from creation payload.

```java
@PostMapping("/api/v1/payments")
public ResponseEntity<PaymentResponse> transfer(
    @AuthenticationPrincipal Jwt jwt,
    @RequestHeader("Idempotency-Key") @NotBlank @Size(max=150) String key,
    @Valid @RequestBody CreatePaymentRequest request) {
    PaymentResult result = paymentService.createTransfer(
        UUID.fromString(jwt.getSubject()), key, request);
    return ResponseEntity.status(result.httpStatus())
        .header("Idempotency-Replayed", Boolean.toString(result.replayed()))
        .body(result.response());
}
```

Controller snippet assumes validated JWT subject and injected service. TraceIdFilter generates or validates bounded correlation ID and clears MDC in finally. GlobalExceptionHandler returns stable error code, safe message and trace ID. Map validation to 400, unauthenticated to 401, forbidden to 403, missing resource to 404, idempotency mismatch to 409, business rejection to 422, lock timeout/deadlock to retryable 503, unexpected integrity errors to 500. Do not leak SQL or exception internals. Replayed business failures use stored response contract rather than newly generated exception bodies.

## 7. Financial service design

### 7.1 PaymentService.createTransfer

Public Spring-managed method, `@Transactional(isolation = Isolation.READ_COMMITTED)`. No self-invocation or asynchronous work inside transaction. The following is executable-order pseudocode, not a complete Java class.

```text
Validate request, positive amount, distinct IDs, INR, key length.
SET LOCAL lock_timeout = '2000ms' (validated configuration).
Read account identities to determine relevant users; lock users in DB UUID order.
Recheck caller ACTIVE/CUSTOMER and source ownership; reject unauthorized.
Reserve scoped idempotency key; if duplicate, compare hash and replay terminal result.
Lock both accounts ORDER BY id FOR UPDATE; recheck ownership, status and currency.
Validate destination eligibility; normal customer transfer cannot target treasury.
Evaluate risk and balance/overflow/version checks before financial writes.
Insert INITIATED payment; transition to PROCESSING.
If eligible business rejection: transition FAILED with failure_code;
    write failure audit and terminal idempotency response; return 422 normally.
Otherwise:
    debit source; credit destination; require exactly one row each.
    post balanced ledger header and two entries.
    transition PROCESSING -> SUCCEEDED.
    insert PAYMENT_SUCCEEDED outbox event and audit record.
    complete idempotency record with 201 and serialized response.
    return PaymentResult; Spring commits before controller sends response.
Any unexpected write failure throws unchecked exception and rolls back everything.
```

For consistent replay, do not reevaluate mutable balance or risk checks on terminal replay. Authentication and authorization remain mandatory. Invalid currency/account references that cannot satisfy payment FKs must not create a payment; roll back reservation or persist a failure without payment_id according to the chosen API contract. Proposed policy: reject malformed/unauthorized/missing-account/currency mismatch without reservation persistence; persist eligible insufficient-funds and risk-limit failures. Do not catch technical exceptions and return normally after partial writes.

### 7.2 RiskValidationService

Synchronous local service, no remote call while locks held. Configurable per-transfer limit, daily aggregate amount and rolling velocity count. Limits must be explicitly configured before acceptance. Use successful outgoing customer transfers for policy aggregation, excluding reversal/top-up unless policy explicitly includes them. Use UTC day boundary and consistent clock. User-row locks serialize across multiple accounts; all relevant financial and status-changing paths must share lock order. Use PostgreSQL numeric SUM and checked conversion. Account eligibility, funds and overflow checked on locked rows.

### 7.3 AccountService

Create zero-balance account for active CUSTOMER; generate unique account number and audit. Reads enforce ownership. Top-up is an admin-authorized, idempotent treasury-to-customer transfer with balanced OPENING_BALANCE ledger entries and audit/outbox. Use a payment row and lifecycle for traceability (proposed convention; OPENING_BALANCE permits payment_id). Reject self-funding, non-customer target, inactive accounts, wrong currency, insufficient treasury funds and overflow. Same lock order as payment service. No direct balance minting.

### 7.4 Treasury blocker

Proposed identity: SYSTEM user `treasury@payflow.invalid`, reserved account `SYSTEM_TREASURY_INR`, INR, ACTIVE, non-null user_id. SYSTEM cannot log in. All balances nonnegative. Starting every account at zero means transfers conserve zero total; positive initial capital cannot arise from balanced internal transfers. Do not seed positive treasury balance without an approved opening-capital accounting convention. Funding and full end-to-end financial acceptance remain blocked on this decision. Test fixtures may use an explicitly documented synthetic opening balance for isolated transfer tests, but that is not a production genesis policy and cannot prove reconciliation correctness.

### 7.5 ReversalService

Admin authorization; full reversal only. Reserve operation-scoped idempotency key, read original payment, lock relevant users/accounts then original payment and revalidate. Original must be SUCCEEDED, ordinary transfer, not itself a reversal. Check existing reversal and sufficient funds in original receiver. Insert new payment with swapped accounts, same amount/currency and reverses_payment_id. Execute lifecycle, balance updates, PAYMENT_REVERSAL ledger, outbox, audit and response atomically. Original remains SUCCEEDED. Unique reversal constraint prevents duplicate reversal; serialize on original payment and map conflicts safely. Existing unique constraint covers even failed reversal rows, so proposed policy is not to persist a linked failed reversal payment; store failure response without payment_id or roll back according to error class. New key can retry after funds become available. No overdraft.

## 8. Reconciliation and invariants

Run consistent snapshot checks, report mismatches without modifying ledger. Example checks:

```sql
-- Headers with missing, unequal or unexpected lines (two-line model).
SELECT t.id FROM ledger_transactions t LEFT JOIN ledger_entries e
 ON e.ledger_transaction_id=t.id
GROUP BY t.id
HAVING count(e.id)<>2
 OR count(*) FILTER (WHERE e.entry_type='DEBIT')<>1
 OR count(*) FILTER (WHERE e.entry_type='CREDIT')<>1
 OR coalesce(sum(CASE WHEN e.entry_type='DEBIT' THEN -e.amount_minor::numeric
                      ELSE e.amount_minor::numeric END),0)<>0
 OR count(DISTINCT e.currency)<>1;
-- Successful payments missing ledger headers.
SELECT p.id FROM payments p LEFT JOIN ledger_transactions t ON t.payment_id=p.id
WHERE p.status='SUCCEEDED' AND t.id IS NULL;
-- Projection differences; assumes approved zero-origin journal model.
SELECT a.id,a.balance_minor,coalesce(sum(CASE WHEN e.entry_type='DEBIT'
 THEN -e.amount_minor::numeric ELSE e.amount_minor::numeric END),0) AS expected
FROM accounts a LEFT JOIN ledger_entries e ON e.account_id=a.id
GROUP BY a.id,a.balance_minor
HAVING a.balance_minor<>coalesce(sum(CASE WHEN e.entry_type='DEBIT'
 THEN -e.amount_minor::numeric ELSE e.amount_minor::numeric END),0);
```

Also verify each payment-backed ledger matches payment amount, sender debit, receiver credit, currency and transaction type; no failed payment has posted ledger; no duplicate headers; outbox event counts and terminal idempotency responses match operation. Opening-capital policy may require revising projection query explicitly. V5 is not a complete database-enforced accounting engine: aggregate balancing and late-insert protection remain application/reconciliation responsibilities unless additional DDL is approved.

## 9. Acceptance test matrix

Use PostgreSQL 16 Testcontainers with actual V1–V5, no H2. Use unique fixture identities or disposable database per suite; never disable immutability to clean ordinary tests. Concurrent tests use separate threads/transactions, barriers and bounded waits, with executor cleanup in finally. Assert committed state after transactions finish.

| ID | Test | Expected |
|---|---|---|
| T01 | Fresh Flyway migration and validate | All five successful |
| T02 | Registration | BCrypt hash, CUSTOMER role |
| T03 | Invalid JWT | 401 |
| T04 | Unauthorized account | 403 |
| T05 | Create account | Zero balance |
| T06 | Transfer | 201, one payment, two ledger lines, one event |
| T07 | Insufficient funds | 422, no balance mutation, replayable |
| T08 | Negative/zero amount | 400 |
| T09 | Same account | 400 |
| T10 | Currency mismatch | No mutation |
| T11 | Concurrent debits | No overdraft; correct final ledger |
| T12 | Concurrent identical key | One execution; replay or retryable timeout |
| T13 | Same key different payload | 409 |
| T14 | Opposite-direction transfers | No persistent deadlock; bounded retry |
| T15 | Credit overflow | No partial debit |
| T16 | Ledger failure after debit | Entire transaction rolls back |
| T17 | Outbox failure | Entire transaction rolls back |
| T18 | Ledger UPDATE | Rejected |
| T19 | Ledger DELETE | Rejected |
| T20 | Ledger TRUNCATE | Rejected |
| T21 | Ledger header mutation | Rejected |
| T22 | Illegal status transition | Rejected |
| T23 | Reversal | Compensating payment, original unchanged |
| T24 | Concurrent reversal | At most one succeeds |
| T25 | Concurrent user risk limits across accounts | Limits respected |
| T26 | Reconciliation | No unexplained differences after approved genesis |
| T27 | Duplicate top-up | No duplicate funding |
| T28 | SYSTEM login | Rejected |
| T29 | Ambiguous commit retry | Same key resolves committed result |
| T30 | Runtime role permissions | Cannot disable triggers or perform DDL |

## 10. Implementation sequence and release gate

- [ ] 2.1 Foundation: Maven, config, Flyway fresh schema validation.
- [ ] 2.2 Domain records, enums, DTOs and row mappers.
- [ ] 2.3 All ten schema-aligned repository contracts.
- [ ] 2.4 Security, JWT, registration/login and RBAC.
- [ ] 2.5 Account service and approved treasury genesis.
- [ ] 2.6 Payment service, risk policy and transaction boundaries.
- [ ] 2.7 Ledger and idempotency service.
- [ ] 2.8 Reversal service.
- [ ] 2.9 Controllers, exception mapping and trace IDs.
- [ ] 2.10 Integration/concurrency/security tests.
- [ ] 2.11 Financial core acceptance: clean build, migrations, all invariants and tests pass.

Only after financial core acceptance implement Kafka publisher/consumer, notification, asynchronous risk analytics, reconciliation worker, Redis, observability and cloud deployment.

## 11. Open decisions and limitations

- Treasury genesis accounting is unresolved; no production seed is supplied.
- Risk threshold values, JWT issuer/key provisioning, token lifetime and admin provisioning require configuration/approval.
- Proposed API conventions: admin-only top-up and full reversal, stable error response, persisted eligible business failures, payment-backed top-up, user-row lock hierarchy. These are implementation decisions, not claims of previously approved HLD details.
- V5 protects UPDATE/DELETE/TRUNCATE of ledger but not late INSERT or all payment field changes. Runtime grants and service boundaries are required; stronger database enforcement would need separate review.
- This document is an LLD with reference SQL and Java snippets, not the promised complete file-by-file source implementation. No compilation, live database migration or tests were performed. Do not mark acceptance complete until verified.
