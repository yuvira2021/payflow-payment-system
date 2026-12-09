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
