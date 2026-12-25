-- 0017: bind each idempotency key to the request payload without storing secrets.
BEGIN;

ALTER TABLE public.staff_account_requests
  ADD COLUMN IF NOT EXISTS payload_hash TEXT NOT NULL DEFAULT '';

COMMIT;
