-- Local-only catalog test for Migration 0025.
-- This test is read-only in effect: it runs inside a transaction and rolls back.

\set ON_ERROR_STOP on

BEGIN;

DO $$
DECLARE
  v_admin_limit bigint;
  v_reports_limit bigint;
  v_admin_public boolean;
BEGIN
  SELECT file_size_limit, public
    INTO v_admin_limit, v_admin_public
  FROM storage.buckets
  WHERE id = 'admin_documents';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'admin_documents bucket is missing';
  END IF;
  IF v_admin_public IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'admin_documents bucket must remain private';
  END IF;
  IF v_admin_limit IS DISTINCT FROM 10485760::bigint THEN
    RAISE EXCEPTION 'admin_documents file_size_limit must be 10485760, got %', v_admin_limit;
  END IF;

  SELECT file_size_limit
    INTO v_reports_limit
  FROM storage.buckets
  WHERE id = 'reports';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'reports bucket is missing';
  END IF;
  IF v_reports_limit IS DISTINCT FROM NULL::bigint THEN
    RAISE EXCEPTION 'reports file_size_limit changed unexpectedly: %', v_reports_limit;
  END IF;
END
$$;

ROLLBACK;
