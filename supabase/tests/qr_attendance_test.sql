-- Static/local regression test for Migration 0019.
-- Requires caller-owned local fixtures; never run against Production.
BEGIN;

DO $$
DECLARE
  v_token text;
  v_row record;
BEGIN
  IF to_regprocedure('public.issue_student_qr_token(uuid)') IS NULL
     OR to_regprocedure('public.record_qr_attendance(text,uuid,timestamptz)') IS NULL THEN
    RAISE EXCEPTION 'QR attendance RPCs are missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public' AND indexname = 'students_qr_token_hash_uq'
  ) THEN
    RAISE EXCEPTION 'QR token uniqueness index is missing';
  END IF;
  IF has_function_privilege('anon', 'public.record_qr_attendance(text,uuid,timestamptz)', 'EXECUTE') THEN
    RAISE EXCEPTION 'anon must not execute QR attendance RPC';
  END IF;
  IF has_function_privilege('authenticated', 'public.record_qr_attendance(text,uuid,timestamptz)', 'EXECUTE') IS NOT TRUE THEN
    RAISE EXCEPTION 'authenticated must execute QR attendance RPC';
  END IF;
  -- Runtime fixture cases (valid token, revoked token, out-of-scope student,
  -- other session, duplicate and concurrent calls) are intentionally executed
  -- by the local HTTP/RPC harness with owned fixtures, not by this catalog test.
END $$;

ROLLBACK;
