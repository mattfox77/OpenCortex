-- 031_dashboard_passkeys.sql
BEGIN;

CREATE TABLE IF NOT EXISTS public.dashboard_passkeys (
  ref bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  principal_id text NOT NULL REFERENCES public.principals(id) ON DELETE CASCADE,
  credential_id bytea NOT NULL UNIQUE,
  public_key bytea NOT NULL,
  sign_count bigint NOT NULL CHECK (sign_count BETWEEN 0 AND 4294967295),
  backup_eligible boolean NOT NULL,
  browser text NOT NULL,
  hostname text NOT NULL,
  last_used timestamptz NOT NULL,
  owner_id text NOT NULL DEFAULT public.request_owner_id()
);

CREATE TABLE IF NOT EXISTS public.dashboard_sessions (
  ref bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  passkey_ref bigint NOT NULL REFERENCES public.dashboard_passkeys(ref) ON DELETE CASCADE,
  token_hash bytea NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
  browser text NOT NULL,
  hostname text NOT NULL,
  last_used timestamptz NOT NULL,
  expires_at timestamptz NOT NULL,
  owner_id text NOT NULL DEFAULT public.request_owner_id()
);

CREATE TABLE IF NOT EXISTS public.dashboard_passkey_codes (
  code_hash bytea PRIMARY KEY CHECK (octet_length(code_hash) = 32),
  principal_id text NOT NULL REFERENCES public.principals(id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL,
  owner_id text NOT NULL DEFAULT public.request_owner_id()
);

CREATE INDEX IF NOT EXISTS dashboard_passkeys_principal ON public.dashboard_passkeys(principal_id);
CREATE INDEX IF NOT EXISTS dashboard_sessions_passkey ON public.dashboard_sessions(passkey_ref);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['dashboard_passkeys','dashboard_sessions','dashboard_passkey_codes'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('DROP POLICY IF EXISTS dashboard_owner ON public.%I', t);
    EXECUTE format('CREATE POLICY dashboard_owner ON public.%I USING (owner_id = public.request_owner_id()) WITH CHECK (owner_id = public.request_owner_id())', t);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO opencortex_memory_api', t);
  END LOOP;
END
$$;
GRANT USAGE ON SEQUENCE public.dashboard_passkeys_ref_seq, public.dashboard_sessions_ref_seq TO opencortex_memory_api;

COMMIT;
