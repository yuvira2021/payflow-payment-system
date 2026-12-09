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
