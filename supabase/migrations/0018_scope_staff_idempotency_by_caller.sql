-- 0018: scope staff-account idempotency keys to their caller.
BEGIN;

ALTER TABLE public.staff_account_requests
  DROP CONSTRAINT IF EXISTS staff_account_requests_pkey;

ALTER TABLE public.staff_account_requests
  ADD CONSTRAINT staff_account_requests_pkey
  PRIMARY KEY (created_by, idempotency_key);

COMMIT;
