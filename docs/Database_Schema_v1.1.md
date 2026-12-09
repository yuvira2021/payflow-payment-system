# PayFlow — Database Schema & Flyway Migrations v1.1

**Status:** proposed consolidated baseline; PostgreSQL 16.16; HLD v1.1 retained. Source: uploaded `payflow_schema.sql`, Database Guide v1.0 and Phase 1 gap review. All 10 business tables and 78 original columns retained. No live database changes performed.

## Deployment contract

Use the five scripts below only for a fresh database. Save each SQL block under `payment-core/src/main/resources/db/migration/` using its heading filename. Flyway manages transactions; do not wrap these files in explicit BEGIN/COMMIT. Use a migration owner distinct from the runtime role. Do not replace applied migrations. The existing dump contains no Flyway history table; confirm database/schema/history and actual migration files before adopting any baseline. No automatic baseline or repair is prescribed.

## Entity inventory

| Table | Columns | Purpose |
|---|---:|---|
| `users` | 6 | Identity and roles |
| `accounts` | 8 | Wallet balance projection |
| `payments` | 11 | Payment lifecycle and reversals |
| `ledger_transactions` | 5 | Journal headers |
| `ledger_entries` | 7 | Immutable journal lines |
| `idempotency_records` | 10 | Request replay |
| `outbox_events` | 11 | Durable event publication |
| `inbox_events` | 4 | Consumer deduplication |
| `audit_logs` | 8 | Operational audit |
| `reconciliation_records` | 8 | Mismatch tracking |

## Five complete migration scripts

### V1__create_identity_and_accounts.sql

```sql
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;

CREATE TABLE public.users (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    email character varying(255) NOT NULL,
    password_hash character varying(255) NOT NULL,
    role character varying(30) DEFAULT 'CUSTOMER'::character varying NOT NULL,
    status character varying(30) DEFAULT 'ACTIVE'::character varying NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_users_role CHECK (((role)::text = ANY ((ARRAY['CUSTOMER'::character varying, 'ADMIN'::character varying, 'SYSTEM'::character varying])::text[]))),
    CONSTRAINT chk_users_status CHECK (((status)::text = ANY ((ARRAY['ACTIVE'::character varying, 'SUSPENDED'::character varying, 'CLOSED'::character varying])::text[])))
);

CREATE TABLE public.accounts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    account_number character varying(40) NOT NULL,
    currency character(3) DEFAULT 'INR'::bpchar NOT NULL,
    balance_minor bigint DEFAULT 0 NOT NULL,
    status character varying(30) DEFAULT 'ACTIVE'::character varying NOT NULL,
    version bigint DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_accounts_balance CHECK ((balance_minor >= 0)),
    CONSTRAINT chk_accounts_currency CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT chk_accounts_status CHECK (((status)::text = ANY ((ARRAY['ACTIVE'::character varying, 'SUSPENDED'::character varying, 'CLOSED'::character varying])::text[]))),
    CONSTRAINT chk_accounts_version CHECK ((version >= 0))
);

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT uk_accounts_account_number UNIQUE (account_number);

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT uk_accounts_id_currency UNIQUE (id, currency);

ALTER TABLE ONLY public.users
    ADD CONSTRAINT uk_users_email UNIQUE (email);

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);

CREATE INDEX idx_accounts_user_id ON public.accounts USING btree (user_id);

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id);
```

### V2__create_payments_and_ledger.sql

```sql
CREATE TABLE public.payments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    reference character varying(60) NOT NULL,
    sender_account_id uuid NOT NULL,
    receiver_account_id uuid NOT NULL,
    amount_minor bigint NOT NULL,
    currency character(3) NOT NULL,
    status character varying(30) NOT NULL,
    failure_code character varying(80),
    reverses_payment_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_payments_amount CHECK ((amount_minor > 0)),
    CONSTRAINT chk_payments_currency CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT chk_payments_different_accounts CHECK ((sender_account_id <> receiver_account_id)),
    CONSTRAINT chk_payments_status CHECK (((status)::text = ANY ((ARRAY['INITIATED'::character varying, 'PROCESSING'::character varying, 'SUCCEEDED'::character varying, 'FAILED'::character varying, 'CANCELLED'::character varying, 'REVERSED'::character varying])::text[])))
);

CREATE TABLE public.ledger_transactions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    payment_id uuid,
    transaction_type character varying(40) NOT NULL,
    status character varying(30) DEFAULT 'POSTED'::character varying NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_ledger_transaction_status CHECK (((status)::text = ANY ((ARRAY['POSTED'::character varying, 'VOIDED'::character varying])::text[]))),
    CONSTRAINT chk_ledger_transaction_type CHECK (((transaction_type)::text = ANY ((ARRAY['OPENING_BALANCE'::character varying, 'PAYMENT_TRANSFER'::character varying, 'PAYMENT_REVERSAL'::character varying])::text[])))
);

CREATE TABLE public.ledger_entries (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    ledger_transaction_id uuid NOT NULL,
    account_id uuid NOT NULL,
    entry_type character varying(10) NOT NULL,
    amount_minor bigint NOT NULL,
    currency character(3) NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_ledger_entry_amount CHECK ((amount_minor > 0)),
    CONSTRAINT chk_ledger_entry_currency CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT chk_ledger_entry_type CHECK (((entry_type)::text = ANY ((ARRAY['DEBIT'::character varying, 'CREDIT'::character varying])::text[])))
);

ALTER TABLE ONLY public.ledger_entries
    ADD CONSTRAINT ledger_entries_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.ledger_transactions
    ADD CONSTRAINT ledger_transactions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT uk_payments_reference UNIQUE (reference);

CREATE INDEX idx_ledger_entries_account_created ON public.ledger_entries USING btree (account_id, created_at DESC);

CREATE INDEX idx_ledger_entries_transaction ON public.ledger_entries USING btree (ledger_transaction_id);

CREATE INDEX idx_payments_receiver_created ON public.payments USING btree (receiver_account_id, created_at DESC);

CREATE INDEX idx_payments_sender_created ON public.payments USING btree (sender_account_id, created_at DESC);

CREATE INDEX idx_payments_status_created ON public.payments USING btree (status, created_at);

CREATE UNIQUE INDEX uk_payment_reversal ON public.payments USING btree (reverses_payment_id) WHERE (reverses_payment_id IS NOT NULL);

CREATE UNIQUE INDEX uk_payment_transfer_ledger ON public.ledger_transactions USING btree (payment_id) WHERE ((transaction_type)::text = 'PAYMENT_TRANSFER'::text);

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT fk_payments_receiver_currency FOREIGN KEY (receiver_account_id, currency) REFERENCES public.accounts(id, currency);

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT fk_payments_sender_currency FOREIGN KEY (sender_account_id, currency) REFERENCES public.accounts(id, currency);

ALTER TABLE ONLY public.ledger_entries
    ADD CONSTRAINT ledger_entries_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(id);

ALTER TABLE ONLY public.ledger_entries
    ADD CONSTRAINT ledger_entries_ledger_transaction_id_fkey FOREIGN KEY (ledger_transaction_id) REFERENCES public.ledger_transactions(id);

ALTER TABLE ONLY public.ledger_transactions
    ADD CONSTRAINT ledger_transactions_payment_id_fkey FOREIGN KEY (payment_id) REFERENCES public.payments(id);

ALTER TABLE ONLY public.payments
    ADD CONSTRAINT payments_reverses_payment_id_fkey FOREIGN KEY (reverses_payment_id) REFERENCES public.payments(id);
```

### V3__create_idempotency_outbox_and_inbox.sql

```sql
CREATE TABLE public.idempotency_records (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    scope character varying(120) NOT NULL,
    idempotency_key character varying(150) NOT NULL,
    request_hash character varying(128) NOT NULL,
    payment_id uuid,
    response_status integer,
    response_body jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    status character varying(20) DEFAULT 'IN_PROGRESS'::character varying NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_idempotency_status CHECK (((status)::text = ANY ((ARRAY['IN_PROGRESS'::character varying, 'COMPLETED'::character varying, 'FAILED'::character varying])::text[])))
);

CREATE TABLE public.outbox_events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    aggregate_type character varying(100) NOT NULL,
    aggregate_id uuid NOT NULL,
    event_type character varying(100) NOT NULL,
    event_version integer DEFAULT 1 NOT NULL,
    payload jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    published_at timestamp with time zone,
    attempts integer DEFAULT 0 NOT NULL,
    locked_until timestamp with time zone,
    last_error text,
    CONSTRAINT chk_outbox_attempts CHECK ((attempts >= 0)),
    CONSTRAINT chk_outbox_event_version CHECK ((event_version > 0))
);

CREATE TABLE public.inbox_events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    consumer_name character varying(100) NOT NULL,
    event_id uuid NOT NULL,
    processed_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY public.idempotency_records
    ADD CONSTRAINT idempotency_records_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.inbox_events
    ADD CONSTRAINT inbox_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.outbox_events
    ADD CONSTRAINT outbox_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.idempotency_records
    ADD CONSTRAINT uk_idempotency_scope_key UNIQUE (scope, idempotency_key);

ALTER TABLE ONLY public.inbox_events
    ADD CONSTRAINT uk_inbox_consumer_event UNIQUE (consumer_name, event_id);

CREATE INDEX idx_outbox_unpublished ON public.outbox_events USING btree (created_at) WHERE (published_at IS NULL);

ALTER TABLE ONLY public.idempotency_records
    ADD CONSTRAINT idempotency_records_payment_id_fkey FOREIGN KEY (payment_id) REFERENCES public.payments(id);
```

### V4__create_audit_and_reconciliation.sql

```sql
CREATE TABLE public.audit_logs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    actor_id uuid,
    action character varying(100) NOT NULL,
    entity_type character varying(100) NOT NULL,
    entity_id uuid,
    correlation_id character varying(100),
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.reconciliation_records (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    account_id uuid NOT NULL,
    expected_balance_minor bigint NOT NULL,
    actual_balance_minor bigint NOT NULL,
    difference_minor bigint NOT NULL,
    status character varying(30) DEFAULT 'MISMATCH'::character varying NOT NULL,
    checked_at timestamp with time zone DEFAULT now() NOT NULL,
    resolved_at timestamp with time zone,
    CONSTRAINT chk_reconciliation_status CHECK (((status)::text = ANY ((ARRAY['MATCHED'::character varying, 'MISMATCH'::character varying, 'UNDER_REVIEW'::character varying, 'RESOLVED'::character varying])::text[])))
);

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.reconciliation_records
    ADD CONSTRAINT reconciliation_records_pkey PRIMARY KEY (id);

CREATE INDEX idx_audit_actor ON public.audit_logs USING btree (actor_id, created_at DESC);

CREATE INDEX idx_audit_entity ON public.audit_logs USING btree (entity_type, entity_id, created_at DESC);

CREATE INDEX idx_reconciliation_account_checked ON public.reconciliation_records USING btree (account_id, checked_at DESC);

ALTER TABLE ONLY public.audit_logs
    ADD CONSTRAINT audit_logs_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.users(id);

ALTER TABLE ONLY public.reconciliation_records
    ADD CONSTRAINT reconciliation_records_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(id);
```

### V5__enforce_financial_integrity.sql

```sql
CREATE FUNCTION public.prevent_ledger_mutation() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    RAISE EXCEPTION 'ledger_entries are immutable and cannot be updated or deleted';
END;
$$;

CREATE TRIGGER trg_ledger_entries_immutable BEFORE DELETE OR UPDATE ON public.ledger_entries FOR EACH ROW EXECUTE FUNCTION public.prevent_ledger_mutation();

-- GAP-01: currency consistency (existing account FK retained).
ALTER TABLE public.ledger_entries ADD CONSTRAINT fk_ledger_entries_account_currency
    FOREIGN KEY (account_id, currency) REFERENCES public.accounts(id, currency);

-- GAP-02: payment-backed ledger headers require a payment.
ALTER TABLE public.ledger_transactions ADD CONSTRAINT chk_ledger_payment_required
    CHECK (transaction_type = 'OPENING_BALANCE' OR payment_id IS NOT NULL);

-- GAP-03: at most one payment-backed ledger header per payment,
-- including protection against mixing transfer and reversal headers.
CREATE UNIQUE INDEX uk_payment_reversal_ledger ON public.ledger_transactions(payment_id)
    WHERE transaction_type = 'PAYMENT_REVERSAL';
CREATE UNIQUE INDEX uk_payment_backed_ledger ON public.ledger_transactions(payment_id)
    WHERE transaction_type IN ('PAYMENT_TRANSFER', 'PAYMENT_REVERSAL');

-- GAP-04: completed requests must be replayable.
ALTER TABLE public.idempotency_records ADD CONSTRAINT chk_idempotency_completed_response
    CHECK (status <> 'COMPLETED' OR (response_status BETWEEN 100 AND 599
        AND response_status IS NOT NULL AND response_body IS NOT NULL
        AND response_body <> 'null'::jsonb));

-- GAP-05: preserve terminal payment states; reversal is a new payment.
CREATE FUNCTION public.guard_payment_transition() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status AND NOT (
        (OLD.status = 'INITIATED' AND NEW.status IN ('PROCESSING','CANCELLED','FAILED')) OR
        (OLD.status = 'PROCESSING' AND NEW.status IN ('SUCCEEDED','FAILED','CANCELLED'))
    ) THEN
        RAISE EXCEPTION 'Illegal payment transition: % -> %', OLD.status, NEW.status;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_payment_transition BEFORE UPDATE OF status ON public.payments
    FOR EACH ROW EXECUTE FUNCTION public.guard_payment_transition();

-- Protect posted ledger headers as well as entries. No VOIDED transition
-- through ordinary application updates; use compensating transactions.
CREATE FUNCTION public.prevent_ledger_header_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'Ledger transaction headers are immutable';
END;
$$;
CREATE TRIGGER trg_ledger_headers_immutable BEFORE UPDATE OR DELETE ON public.ledger_transactions
    FOR EACH ROW EXECUTE FUNCTION public.prevent_ledger_header_mutation();
CREATE TRIGGER trg_ledger_entries_no_truncate BEFORE TRUNCATE ON public.ledger_entries
    FOR EACH STATEMENT EXECUTE FUNCTION public.prevent_ledger_mutation();
CREATE TRIGGER trg_ledger_headers_no_truncate BEFORE TRUNCATE ON public.ledger_transactions
    FOR EACH STATEMENT EXECUTE FUNCTION public.prevent_ledger_header_mutation();
```

## Existing database upgrade (alternative, not a sixth fresh-install script)

Run the following read-only preflight first. Every query must return zero rows; investigate mismatches without rewriting historical ledger entries.

```sql
SELECT le.id FROM public.ledger_entries le JOIN public.accounts a ON a.id=le.account_id WHERE le.currency <> a.currency;
SELECT id FROM public.ledger_transactions WHERE transaction_type IN ('PAYMENT_TRANSFER','PAYMENT_REVERSAL') AND payment_id IS NULL;
SELECT payment_id, count(*) FROM public.ledger_transactions WHERE transaction_type IN ('PAYMENT_TRANSFER','PAYMENT_REVERSAL') GROUP BY payment_id HAVING count(*) > 1;
SELECT id FROM public.idempotency_records WHERE status='COMPLETED' AND (response_status IS NULL OR response_status NOT BETWEEN 100 AND 599 OR response_body IS NULL OR response_body='null'::jsonb);
```

After verifying the actual migration history, save the following as the next unused Flyway version (for example V6__harden_financial_integrity.sql only if V1–V5 are genuinely applied). This assumes the uploaded schema is unchanged. Do not execute both this upgrade and the consolidated V5.

```sql
-- GAP-01: currency consistency (existing account FK retained).
ALTER TABLE public.ledger_entries ADD CONSTRAINT fk_ledger_entries_account_currency
    FOREIGN KEY (account_id, currency) REFERENCES public.accounts(id, currency);

-- GAP-02: payment-backed ledger headers require a payment.
ALTER TABLE public.ledger_transactions ADD CONSTRAINT chk_ledger_payment_required
    CHECK (transaction_type = 'OPENING_BALANCE' OR payment_id IS NOT NULL);

-- GAP-03: at most one payment-backed ledger header per payment,
-- including protection against mixing transfer and reversal headers.
CREATE UNIQUE INDEX uk_payment_reversal_ledger ON public.ledger_transactions(payment_id)
    WHERE transaction_type = 'PAYMENT_REVERSAL';
CREATE UNIQUE INDEX uk_payment_backed_ledger ON public.ledger_transactions(payment_id)
    WHERE transaction_type IN ('PAYMENT_TRANSFER', 'PAYMENT_REVERSAL');

-- GAP-04: completed requests must be replayable.
ALTER TABLE public.idempotency_records ADD CONSTRAINT chk_idempotency_completed_response
    CHECK (status <> 'COMPLETED' OR (response_status BETWEEN 100 AND 599
        AND response_status IS NOT NULL AND response_body IS NOT NULL
        AND response_body <> 'null'::jsonb));

-- GAP-05: preserve terminal payment states; reversal is a new payment.
CREATE FUNCTION public.guard_payment_transition() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status AND NOT (
        (OLD.status = 'INITIATED' AND NEW.status IN ('PROCESSING','CANCELLED','FAILED')) OR
        (OLD.status = 'PROCESSING' AND NEW.status IN ('SUCCEEDED','FAILED','CANCELLED'))
    ) THEN
        RAISE EXCEPTION 'Illegal payment transition: % -> %', OLD.status, NEW.status;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_payment_transition BEFORE UPDATE OF status ON public.payments
    FOR EACH ROW EXECUTE FUNCTION public.guard_payment_transition();

-- Protect posted ledger headers as well as entries. No VOIDED transition
-- through ordinary application updates; use compensating transactions.
CREATE FUNCTION public.prevent_ledger_header_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'Ledger transaction headers are immutable';
END;
$$;
CREATE TRIGGER trg_ledger_headers_immutable BEFORE UPDATE OR DELETE ON public.ledger_transactions
    FOR EACH ROW EXECUTE FUNCTION public.prevent_ledger_header_mutation();
CREATE TRIGGER trg_ledger_entries_no_truncate BEFORE TRUNCATE ON public.ledger_entries
    FOR EACH STATEMENT EXECUTE FUNCTION public.prevent_ledger_mutation();
CREATE TRIGGER trg_ledger_headers_no_truncate BEFORE TRUNCATE ON public.ledger_transactions
    FOR EACH STATEMENT EXECUTE FUNCTION public.prevent_ledger_header_mutation();
```

## GAP-06 — Ledger balancing and reconciliation

The HLD assigns aggregate balancing to Java and reconciliation. The following diagnostic is executable SQL, not a migration constraint. It detects empty headers and unequal debit/credit totals by currency. A zero-row result on an empty database is not proof of correctness.

```sql
SELECT lt.id, le.currency,
       count(le.id) AS entries,
       coalesce(sum(le.amount_minor) FILTER (WHERE le.entry_type='DEBIT'),0) AS debits,
       coalesce(sum(le.amount_minor) FILTER (WHERE le.entry_type='CREDIT'),0) AS credits
FROM public.ledger_transactions lt LEFT JOIN public.ledger_entries le ON le.ledger_transaction_id=lt.id
GROUP BY lt.id, le.currency
HAVING count(le.id)<2 OR coalesce(sum(le.amount_minor) FILTER (WHERE le.entry_type='DEBIT'),0) <> coalesce(sum(le.amount_minor) FILTER (WHERE le.entry_type='CREDIT'),0);
```

Java must atomically create the payment, lock accounts in deterministic order, validate ownership/currency/risk, update balances, insert balanced journal lines, complete idempotency and insert outbox. Enforce exactly the expected accounts, amounts, currency and ledger type for each payment. SQL uniqueness alone cannot guarantee existence or correctness of journal lines. The transition trigger is defense in depth, not a substitute for conditional updates; it does not restrict initial INSERT status or changes to other payment fields. `REVERSED` and `VOIDED` remain legacy allowed values for compatibility; new code must not use them to rewrite posted history. The transition policy (including early failure/cancellation) is a proposed implementation decision.

## Runtime role hardening (administrator template)

Replace `payflow_app` with the actual non-owner runtime role. Ensure it is not a superuser, does not inherit owner privileges, and has no alternative grants allowing mutation. Configure privileges for other tables according to repository needs. Do not execute blindly.

```sql
REVOKE UPDATE, DELETE, TRUNCATE ON public.ledger_entries, public.ledger_transactions FROM PUBLIC, payflow_app;
GRANT USAGE ON SCHEMA public TO payflow_app;
GRANT SELECT, INSERT ON public.ledger_entries, public.ledger_transactions TO payflow_app;
```

## SYSTEM_TREASURY contract (pending approval)

Use a SYSTEM user with reserved email `treasury@payflow.invalid` and account number `SYSTEM_TREASURY_INR`, currency INR. Block interactive SYSTEM login in Java. No new table or nullable owner is required. Do not seed positive balances yet: the initial capital needs a documented genesis counterpart and reconciliation convention compatible with the nonnegative account constraint. Customer wallets start at zero. Subsequent top-ups debit the treasury and credit the customer atomically. The five scripts deliberately contain no seed credentials or fabricated capital.

```sql
SELECT a.id, a.account_number, a.currency, a.balance_minor, u.role
FROM public.accounts a JOIN public.users u ON u.id=a.user_id
WHERE u.role='SYSTEM' OR a.account_number LIKE 'SYSTEM_TREASURY%';
```

## Acceptance checks

- Apply V1–V5 to a disposable empty PostgreSQL database using Flyway; validate migration checksums and compare schema-only dump.
- Verify 10 business tables, 78 columns, original constraints and indexes plus hardening objects.
- With valid fixtures, verify rejection of negative balances, zero amounts, mismatched currency, duplicate idempotency keys, duplicate consumer events, missing payment references, duplicate payment-backed ledger headers, completed idempotency without response and illegal terminal transitions.
- As runtime role, test UPDATE, DELETE and TRUNCATE rejection on both ledger tables; use disposable database and rollback where applicable.
- Test successful transfer, reversal, concurrent debit, duplicate request, rollback and balanced journal/reconciliation through Java integration tests.
- Confirm treasury genesis policy, runtime grants and Flyway history before closing Phase 1.

## Limitations

Static SQL assembly from the uploaded DDL; not executed against PostgreSQL or Flyway in this environment. Existing data, role grants, migration checksums and runtime behavior remain unverified. No HLD rewrite is proposed. The additional cross-type unique index, header immutability and transition trigger are proposed hardening decisions beyond the original guide. Review with Java LLD before deployment.
