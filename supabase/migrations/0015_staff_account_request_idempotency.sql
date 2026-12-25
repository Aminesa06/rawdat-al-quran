-- 0015: private-to-the-service idempotency records for staff account creation.
-- Auth Admin operations are performed by the Edge Function, never by Flutter.
BEGIN;

CREATE TABLE IF NOT EXISTS public.staff_account_requests (
  idempotency_key TEXT PRIMARY KEY,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  auth_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  status TEXT NOT NULL CHECK (status IN ('pending', 'completed', 'failed')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_at TIMESTAMPTZ
);

ALTER TABLE public.staff_account_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.staff_account_requests FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.staff_account_requests TO service_role;

COMMIT;
