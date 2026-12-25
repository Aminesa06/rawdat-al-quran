\set ON_ERROR_STOP on

BEGIN;

DO $$
DECLARE
  rls_enabled BOOLEAN;
BEGIN
  SELECT c.relrowsecurity
    INTO rls_enabled
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public'
    AND c.relname = 'staff_account_requests';

  IF rls_enabled IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'staff_account_requests must have RLS enabled';
  END IF;
END
$$;

DO $$
BEGIN
  IF has_table_privilege('anon', 'public.staff_account_requests', 'SELECT')
     OR has_table_privilege('authenticated', 'public.staff_account_requests', 'SELECT')
     OR has_table_privilege('anon', 'public.staff_account_requests', 'INSERT')
     OR has_table_privilege('authenticated', 'public.staff_account_requests', 'INSERT')
     OR has_table_privilege('anon', 'public.staff_account_requests', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.staff_account_requests', 'UPDATE') THEN
    RAISE EXCEPTION 'anonymous roles must not access staff_account_requests';
  END IF;

  IF NOT has_table_privilege('service_role', 'public.staff_account_requests', 'SELECT')
     OR NOT has_table_privilege('service_role', 'public.staff_account_requests', 'INSERT')
     OR NOT has_table_privilege('service_role', 'public.staff_account_requests', 'UPDATE')
     OR has_table_privilege('service_role', 'public.staff_account_requests', 'DELETE')
     OR has_table_privilege('service_role', 'public.staff_account_requests', 'TRUNCATE')
     OR has_table_privilege('service_role', 'public.staff_account_requests', 'REFERENCES')
     OR has_table_privilege('service_role', 'public.staff_account_requests', 'TRIGGER') THEN
    RAISE EXCEPTION 'service_role ACL is broader or narrower than required';
  END IF;
END
$$;

DO $$
DECLARE
  rls_enabled BOOLEAN;
BEGIN
  SELECT c.relrowsecurity INTO rls_enabled
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relname = 'staff_account_requests';
  IF rls_enabled IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'staff_account_requests RLS changed unexpectedly';
  END IF;
END
$$;

ROLLBACK;

SELECT 'STAFF_ACCOUNT_SECURITY_CATALOG_TEST_DEFINED' AS marker;
