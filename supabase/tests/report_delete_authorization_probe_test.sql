-- Local Supabase-only tests for the read-only report delete authorization probe.
-- Values are supplied from the current storage-security run manifest.
-- No fixture is created here; all fixture and ownership checks are read-only.

\set ON_ERROR_STOP on

\if :{?admin_user_id}
\else
  \echo 'Missing psql variable: admin_user_id' >&2
  \quit 3
\endif
\if :{?main_user_id}
\else
  \echo 'Missing psql variable: main_user_id' >&2
  \quit 3
\endif
\if :{?secondary_user_id}
\else
  \echo 'Missing psql variable: secondary_user_id' >&2
  \quit 3
\endif
\if :{?instructor_user_id}
\else
  \echo 'Missing psql variable: instructor_user_id' >&2
  \quit 3
\endif
\if :{?inactive_user_id}
\else
  \echo 'Missing psql variable: inactive_user_id' >&2
  \quit 3
\endif
\if :{?orphan_path}
\else
  \echo 'Missing psql variable: orphan_path' >&2
  \quit 3
\endif
\if :{?orphan_version}
\else
  \echo 'Missing psql variable: orphan_version' >&2
  \quit 3
\endif
\if :{?registered_report_path}
\else
  \echo 'Missing psql variable: registered_report_path' >&2
  \quit 3
\endif
\if :{?registered_report_version}
\else
  \echo 'Missing psql variable: registered_report_version' >&2
  \quit 3
\endif

BEGIN;

SELECT set_config('probe.admin_user_id', :'admin_user_id', true);
SELECT set_config('probe.main_user_id', :'main_user_id', true);
SELECT set_config('probe.secondary_user_id', :'secondary_user_id', true);
SELECT set_config('probe.instructor_user_id', :'instructor_user_id', true);
SELECT set_config('probe.inactive_user_id', :'inactive_user_id', true);
SELECT set_config('probe.orphan_path', :'orphan_path', true);
SELECT set_config('probe.orphan_version', :'orphan_version', true);
SELECT set_config('probe.registered_report_path', :'registered_report_path', true);
SELECT set_config('probe.registered_report_version', :'registered_report_version', true);

DO $$
DECLARE
  function_oid oid;
  required_user uuid;
  observed_version text;
  registered_count integer;
  expected record;
BEGIN
  function_oid := to_regprocedure('public.authorize_report_delete_candidates(text,text[],text[])');
  IF function_oid IS NULL THEN
    RAISE EXCEPTION 'authorize_report_delete_candidates is missing before authorization tests begin';
  END IF;

  FOREACH required_user IN ARRAY ARRAY[
    current_setting('probe.admin_user_id')::uuid, current_setting('probe.main_user_id')::uuid,
    current_setting('probe.secondary_user_id')::uuid, current_setting('probe.instructor_user_id')::uuid,
    current_setting('probe.inactive_user_id')::uuid
  ] LOOP
    IF NOT EXISTS (SELECT 1 FROM auth.users AS users WHERE users.id = required_user) THEN
      RAISE EXCEPTION 'Manifest user % is not present in local Auth', required_user;
    END IF;
  END LOOP;

  FOR expected IN
    SELECT * FROM (VALUES
      ('admin'::public.user_role, true,  current_setting('probe.admin_user_id')::uuid),
      ('main_supervisor'::public.user_role, true, current_setting('probe.main_user_id')::uuid),
      ('secondary_supervisor'::public.user_role, true, current_setting('probe.secondary_user_id')::uuid),
      ('instructor'::public.user_role, true, current_setting('probe.instructor_user_id')::uuid),
      ('admin'::public.user_role, false, current_setting('probe.inactive_user_id')::uuid)
    ) AS expected_rows(role, active, user_id)
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM public.profiles AS profiles
      WHERE profiles.id = expected.user_id
        AND profiles.role = expected.role
        AND profiles.is_active IS NOT DISTINCT FROM expected.active
    ) THEN
      RAISE EXCEPTION 'Manifest profile % does not match expected role/active state', expected.user_id;
    END IF;
  END LOOP;

  IF current_setting('probe.orphan_path') = current_setting('probe.registered_report_path') THEN
    RAISE EXCEPTION 'Manifest orphan path must differ from registered report path';
  END IF;
  IF current_setting('probe.orphan_path') !~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'
     OR current_setting('probe.registered_report_path') !~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$' THEN
    RAISE EXCEPTION 'Manifest report paths do not match the approved report path pattern';
  END IF;

  SELECT objects.version INTO observed_version
  FROM storage.objects AS objects
  WHERE objects.bucket_id = 'reports' AND objects.name = current_setting('probe.orphan_path');
  IF observed_version IS DISTINCT FROM current_setting('probe.orphan_version') THEN
    RAISE EXCEPTION 'Manifest orphan fixture does not match storage.objects';
  END IF;
  IF EXISTS (SELECT 1 FROM public.reports AS reports WHERE reports.storage_path = current_setting('probe.orphan_path')) THEN
    RAISE EXCEPTION 'Manifest orphan path unexpectedly has a reports row';
  END IF;

  SELECT count(*) INTO registered_count
  FROM storage.objects AS objects
  JOIN public.reports AS reports ON reports.storage_path = objects.name
  WHERE objects.bucket_id = 'reports'
    AND objects.name = current_setting('probe.registered_report_path')
    AND objects.version = current_setting('probe.registered_report_version');
  IF registered_count <> 1 THEN
    RAISE EXCEPTION 'Manifest registered report does not match exactly one local report/object pair';
  END IF;
END $$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('probe.inactive_user_id'), 'role', 'authenticated')::text, true);
DO $$
DECLARE result_count integer;
BEGIN
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path')], ARRAY[current_setting('probe.orphan_version')]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Inactive Admin was authorized to delete a report object'; END IF;
END $$;

SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('probe.admin_user_id'), 'role', 'authenticated')::text, true);
DO $$
DECLARE result_count integer;
BEGIN
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path')], ARRAY[current_setting('probe.orphan_version')]);
  IF result_count <> 1 THEN RAISE EXCEPTION 'Admin orphan probe returned % rows instead of 1', result_count; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.registered_report_path')], ARRAY[current_setting('probe.registered_report_version')]);
  IF result_count <> 1 THEN RAISE EXCEPTION 'Admin registered-report probe returned % rows instead of 1', result_count; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('other', ARRAY[current_setting('probe.orphan_path')], ARRAY[current_setting('probe.orphan_version')]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Non-reports bucket was authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY['monthly/invalid'], ARRAY[current_setting('probe.orphan_version')]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Malformed report path was authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path')], ARRAY['wrong-version']);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Mismatched version was authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', NULL::text[], ARRAY[current_setting('probe.orphan_version')]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'NULL names array was authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path')], NULL::text[]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'NULL versions array was authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[]::text[], ARRAY[]::text[]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Empty arrays were authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path')], ARRAY[]::text[]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Mismatched arrays were authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[''], ARRAY[current_setting('probe.orphan_version')]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Empty name element was authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path')], ARRAY['']);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Empty version element was authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates(NULL::text, ARRAY[current_setting('probe.orphan_path')], ARRAY[current_setting('probe.orphan_version')]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'NULL bucket was authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path'), NULL::text], ARRAY[current_setting('probe.orphan_version'), current_setting('probe.orphan_version')]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'NULL array element was authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path'), current_setting('probe.orphan_path')], ARRAY[current_setting('probe.orphan_version'), NULL::text]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'NULL version element was authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path'), current_setting('probe.orphan_path')], ARRAY[current_setting('probe.orphan_version'), current_setting('probe.orphan_version')]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Duplicate name/version pair was authorized'; END IF;
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates(
    'reports', ARRAY(SELECT 'monthly/validation/' || n::text || '.pdf' FROM generate_series(1, 501) AS n),
    ARRAY(SELECT 'validation-version-' || n::text FROM generate_series(1, 501) AS n)
  );
  IF result_count <> 0 THEN RAISE EXCEPTION 'More than 500 candidates were authorized'; END IF;
END $$;

SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
DO $$
DECLARE execution_denied boolean := false;
BEGIN
  BEGIN
     PERFORM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path')], ARRAY[current_setting('probe.orphan_version')]);
  EXCEPTION WHEN insufficient_privilege THEN execution_denied := true;
  END;
  IF NOT execution_denied THEN RAISE EXCEPTION 'anon was allowed to execute authorize_report_delete_candidates'; END IF;
END $$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('probe.main_user_id'), 'role', 'authenticated')::text, true);
DO $$
DECLARE result_count integer;
BEGIN
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path')], ARRAY[current_setting('probe.orphan_version')]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Main Supervisor was authorized to delete a report object'; END IF;
END $$;
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('probe.secondary_user_id'), 'role', 'authenticated')::text, true);
DO $$
DECLARE result_count integer;
BEGIN
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path')], ARRAY[current_setting('probe.orphan_version')]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Secondary Supervisor was authorized to delete a report object'; END IF;
END $$;
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('probe.instructor_user_id'), 'role', 'authenticated')::text, true);
DO $$
DECLARE result_count integer;
BEGIN
  SELECT count(*) INTO result_count FROM public.authorize_report_delete_candidates('reports', ARRAY[current_setting('probe.orphan_path')], ARRAY[current_setting('probe.orphan_version')]);
  IF result_count <> 0 THEN RAISE EXCEPTION 'Instructor was authorized to delete a report object'; END IF;
END $$;

DO $$
DECLARE
  function_def text;
  function_owner text;
  function_oid oid;
  public_execute boolean;
  delete_policy_qual text;
  delete_policy_roles name[];
BEGIN
  function_oid := to_regprocedure('public.authorize_report_delete_candidates(text,text[],text[])');
  IF function_oid IS NULL THEN RAISE EXCEPTION 'Authorization function is missing'; END IF;
  SELECT pg_get_functiondef(function_oid), pg_get_userbyid(proowner) INTO function_def, function_owner FROM pg_proc WHERE oid = function_oid;
  function_def := regexp_replace(function_def, '\s+', ' ', 'g');
  SELECT qual, roles INTO delete_policy_qual, delete_policy_roles FROM pg_policies
  WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'reports_storage_delete_admin' AND cmd = 'DELETE';
  IF delete_policy_qual IS NULL THEN RAISE EXCEPTION 'reports_storage_delete_admin DELETE policy is missing'; END IF;
  IF NOT ('authenticated' = ANY(delete_policy_roles)) THEN RAISE EXCEPTION 'reports_storage_delete_admin does not target authenticated'; END IF;
  delete_policy_qual := regexp_replace(delete_policy_qual, '\s+', '', 'g');
  IF position('bucket_id=' IN delete_policy_qual) = 0 OR position('reports' IN delete_policy_qual) = 0
     OR position('current_user_role()' IN delete_policy_qual) = 0 OR position('admin' IN delete_policy_qual) = 0
     OR position('name~' IN delete_policy_qual) = 0 OR position('^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$' IN delete_policy_qual) = 0 THEN
    RAISE EXCEPTION 'reports_storage_delete_admin does not retain the required bucket, role, or path conditions';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = function_oid AND prosecdef) THEN RAISE EXCEPTION 'Authorization function is not SECURITY DEFINER'; END IF;
  -- Local Storage connects as supabase_storage_admin and 0014 leaves that
  -- role as owner. A fresh Cloud creation may instead be owned by postgres.
  -- Both are trusted owners for this function; ordinary application roles are
  -- never accepted here.
  IF function_owner NOT IN ('postgres', 'supabase_storage_admin') THEN
    RAISE EXCEPTION 'Authorization function owner % is not a trusted owner', function_owner;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid = function_oid AND proconfig @> ARRAY['search_path=pg_catalog']::text[]) THEN RAISE EXCEPTION 'Authorization function search_path is not pinned to pg_catalog'; END IF;
  IF NOT has_table_privilege(function_owner, 'storage.objects', 'SELECT') THEN RAISE EXCEPTION 'Authorization function owner lacks SELECT on storage.objects'; END IF;
  SELECT EXISTS (SELECT 1 FROM pg_proc AS functions CROSS JOIN LATERAL aclexplode(COALESCE(functions.proacl, acldefault('f', functions.proowner))) AS acl WHERE functions.oid = function_oid AND acl.grantee = 0 AND acl.privilege_type = 'EXECUTE') INTO public_execute;
  IF public_execute OR has_function_privilege('anon', 'public.authorize_report_delete_candidates(text,text[],text[])', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.authorize_report_delete_candidates(text,text[],text[])', 'EXECUTE')
     OR (function_owner = 'supabase_storage_admin'
         AND NOT has_function_privilege('supabase_storage_admin', 'public.authorize_report_delete_candidates(text,text[],text[])', 'EXECUTE')) THEN
    RAISE EXCEPTION 'Authorization function EXECUTE grants are incorrect';
  END IF;
  IF function_def ~* '\m(INSERT|UPDATE|DELETE|TRUNCATE)\M' THEN RAISE EXCEPTION 'Authorization function contains a write statement'; END IF;
  IF function_def !~ 'current_user_role\(\).*admin' OR function_def !~ 'monthly\|annual\|custom' OR function_def !~ 'objects\.bucket_id\s*=\s*p_bucket_id' OR function_def !~ 'objects\.bucket_id\s*=\s*''reports''' OR function_def !~ 'objects\.name\s*=\s*input_rows\.object_name' OR function_def !~ 'objects\.version\s*=\s*input_rows\.object_version' THEN
    RAISE EXCEPTION 'Authorization function does not retain the required role/path checks';
  END IF;
END $$;

ROLLBACK;
SELECT 'REPORT_DELETE_AUTHORIZATION_PROBE_TESTS_PASSED' AS result;
