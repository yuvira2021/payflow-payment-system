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
