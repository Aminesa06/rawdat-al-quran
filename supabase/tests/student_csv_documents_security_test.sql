-- Local-only regression test for migrations 0020-0023.
-- Requires Local Supabase and owned fixtures for runtime role cases.
BEGIN;

DO $$
DECLARE
  v_proc pg_proc;
  v_acl text[];
BEGIN
  SELECT p.* INTO v_proc
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname = 'append_students_from_csv'
    AND pg_get_function_identity_arguments(p.oid) = 'p_rows jsonb';
  IF NOT FOUND THEN RAISE EXCEPTION 'append_students_from_csv missing'; END IF;
  IF v_proc.prosecdef THEN RAISE EXCEPTION 'CSV import must remain SECURITY INVOKER'; END IF;
  IF v_proc.proconfig IS NULL OR NOT EXISTS (
    SELECT 1 FROM unnest(v_proc.proconfig) x WHERE x = 'search_path=pg_catalog, public'
  ) THEN RAISE EXCEPTION 'CSV import search_path is not fixed'; END IF;
  IF has_function_privilege('anon', 'public.append_students_from_csv(jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'anon must not execute CSV import';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.append_students_from_csv(jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'authenticated must execute CSV import';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'admin_documents' AND public = false) THEN
    RAISE EXCEPTION 'admin_documents bucket must be private';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'admin_documents_delete') THEN
    RAISE EXCEPTION 'admin_documents_delete policy missing';
  END IF;
END $$;

-- Runtime fixture tests for role/scope, atomic rollback, Storage access and
-- metadata failure are intentionally executed only with Local-owned fixtures.
ROLLBACK;
