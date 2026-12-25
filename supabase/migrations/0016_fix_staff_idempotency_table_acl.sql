-- 0016: restrict staff idempotency table privileges to the operations used by
-- the local Auth-admin Edge Function.
BEGIN;

REVOKE ALL ON TABLE public.staff_account_requests FROM service_role;
GRANT SELECT, INSERT, UPDATE ON TABLE public.staff_account_requests TO service_role;

COMMIT;
