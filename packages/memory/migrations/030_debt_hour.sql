-- 030_debt_hour.sql
-- Debt hour (hopworker DEBTHOUR phase 1, Matt 30 Nov 2026): the items Matt started himself that
-- no client is involved in, worked through in a 30-120 minute window, one card at a time.
--
--   debt_cards     one short context card per item (a to-do TD-... or a request RQ-...), made
--                  ahead of time by an hourly job and remade when the item changes (item_hash).
--                  At most 5 lines; an estimate of 2, 10 or 30 minutes; whether an agent could
--                  finish it; the tokens it cost. A failed card keeps its row (status failed).
--   debt_sessions  one Debt hour: its budget and when it started and ended.
--   debt_events    each of Matt's taps on a card: do, hand (to an agent, as a request he still
--                  accepts and closes), snooze (until a date) or drop (with a reason code from
--                  hopworker's reason list; codes are stable, so a retired code keeps its rows).
--                  The item's age and project are kept for later analysis.
--
-- Rows hold keys, codes, counts and the card's short lines only: never a document's contents.
-- Written and read by hopworker's tracker key only: visible to their owner (and admin), not the
-- team. Idempotent like 023-029: a re-run changes nothing.

CREATE TABLE IF NOT EXISTS debt_cards (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  key        text NOT NULL CHECK (key ~ '^(TD-[0-9]{8}-[0-9]{2,3}|RQ-[0-9]{1,9})$'),
  source     text NOT NULL CHECK (source IN ('todo','request')),
  item_hash  text NOT NULL CHECK (item_hash ~ '^[0-9a-f]{64}$'),
  lines      jsonb NOT NULL DEFAULT '[]'
    CHECK (jsonb_typeof(lines) = 'array' AND jsonb_array_length(lines) <= 5),
  est_min    integer NOT NULL DEFAULT 10 CHECK (est_min IN (2,10,30)),
  agent_ok   boolean NOT NULL DEFAULT false,
  made_at    timestamptz NOT NULL DEFAULT now(),
  tokens     bigint NOT NULL DEFAULT 0 CHECK (tokens >= 0),
  status     text NOT NULL CHECK (status IN ('ready','failed','stale')),
  owner_id   text NOT NULL DEFAULT request_owner_id(),
  UNIQUE (owner_id, key)
);

CREATE TABLE IF NOT EXISTS debt_sessions (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  started     timestamptz NOT NULL DEFAULT now(),
  budget_min  integer NOT NULL CHECK (budget_min IN (30,60,90,120)),
  ended       timestamptz CHECK (ended IS NULL OR ended >= started),
  owner_id    text NOT NULL DEFAULT request_owner_id()
);

CREATE TABLE IF NOT EXISTS debt_events (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id   uuid REFERENCES debt_sessions(id) ON DELETE SET NULL,
  key          text NOT NULL CHECK (key ~ '^(TD-[0-9]{8}-[0-9]{2,3}|RQ-[0-9]{1,9})$'),
  source       text NOT NULL CHECK (source IN ('todo','request')),
  action       text NOT NULL CHECK (action IN ('do','hand','snooze','drop')),
  reason_code  text CHECK (reason_code IS NULL OR reason_code ~ '^[a-z][a-z0-9-]{1,39}$'),
  until        date,
  at           timestamptz NOT NULL DEFAULT now(),
  age_days     integer NOT NULL DEFAULT 0 CHECK (age_days >= 0),
  project      text CHECK (project IS NULL OR length(project) BETWEEN 1 AND 80),
  owner_id     text NOT NULL DEFAULT request_owner_id(),
  -- a drop carries a reason and nothing else does; a snooze carries its date
  CHECK ((action = 'drop') = (reason_code IS NOT NULL)),
  CHECK ((action = 'snooze') = (until IS NOT NULL))
);

CREATE INDEX IF NOT EXISTS debt_events_session ON debt_events (session_id, at);
CREATE INDEX IF NOT EXISTS debt_events_key ON debt_events (key, at DESC);

ALTER TABLE debt_cards ENABLE ROW LEVEL SECURITY;
ALTER TABLE debt_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE debt_events ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['debt_cards','debt_sessions','debt_events'] LOOP
    EXECUTE format('DROP POLICY IF EXISTS %1$s_select_policy ON %1$s', t);
    EXECUTE format('DROP POLICY IF EXISTS %1$s_insert_policy ON %1$s', t);
    EXECUTE format('DROP POLICY IF EXISTS %1$s_update_policy ON %1$s', t);
    EXECUTE format('DROP POLICY IF EXISTS %1$s_delete_policy ON %1$s', t);
    EXECUTE format('CREATE POLICY %1$s_select_policy ON %1$s FOR SELECT USING (owner_id = request_owner_id()'
      ' OR (SELECT keys.role FROM keys WHERE keys.hash = request_key_hash()) = ''admin'')', t);
    EXECUTE format('CREATE POLICY %1$s_insert_policy ON %1$s FOR INSERT WITH CHECK (owner_id = request_owner_id())', t);
    EXECUTE format('CREATE POLICY %1$s_update_policy ON %1$s FOR UPDATE USING (owner_id = request_owner_id()) WITH CHECK (owner_id = request_owner_id())', t);
    EXECUTE format('CREATE POLICY %1$s_delete_policy ON %1$s FOR DELETE USING (owner_id = request_owner_id())', t);
  END LOOP;
END
$$;

GRANT SELECT, INSERT, UPDATE, DELETE ON debt_cards, debt_sessions, debt_events TO opencortex_memory_api;
