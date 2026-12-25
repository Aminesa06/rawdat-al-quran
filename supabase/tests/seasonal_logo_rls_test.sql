-- Proposed RLS regression test for 0037.
-- Run only with owned local fixtures and psql -v variables.
-- Required variables:
-- admin_user_id, inactive_admin_user_id, main_user_id,
-- secondary_user_id, instructor_user_id

\if :{?admin_user_id}
\else
  \echo 'BLOCKED: admin_user_id is required'
  \quit 3
\endif
\if :{?inactive_admin_user_id}
\else
  \echo 'BLOCKED: inactive_admin_user_id is required'
  \quit 3
\endif
\if :{?main_user_id}
\else
  \echo 'BLOCKED: main_user_id is required'
  \quit 3
\endif
\if :{?secondary_user_id}
\else
  \echo 'BLOCKED: secondary_user_id is required'
  \quit 3
\endif
\if :{?instructor_user_id}
\else
  \echo 'BLOCKED: instructor_user_id is required'
  \quit 3
\endif

BEGIN;
SET LOCAL row_security = on;

SELECT set_config('seasonal_logo.admin_user_id', :'admin_user_id', true);
SELECT set_config('seasonal_logo.inactive_admin_user_id', :'inactive_admin_user_id', true);
SELECT set_config('seasonal_logo.main_user_id', :'main_user_id', true);
SELECT set_config('seasonal_logo.secondary_user_id', :'secondary_user_id', true);
SELECT set_config('seasonal_logo.instructor_user_id', :'instructor_user_id', true);

DO $$
DECLARE
  v_missing text[] := ARRAY[]::text[];
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = current_setting('seasonal_logo.admin_user_id')::uuid AND role = 'admin' AND is_active = true) THEN
    v_missing := array_append(v_missing, 'active admin');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = current_setting('seasonal_logo.inactive_admin_user_id')::uuid AND role = 'admin' AND is_active = false) THEN
    v_missing := array_append(v_missing, 'inactive admin');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = current_setting('seasonal_logo.main_user_id')::uuid AND role = 'main_supervisor' AND is_active = true) THEN
    v_missing := array_append(v_missing, 'main supervisor');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = current_setting('seasonal_logo.secondary_user_id')::uuid AND role = 'secondary_supervisor' AND is_active = true) THEN
    v_missing := array_append(v_missing, 'secondary supervisor');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = current_setting('seasonal_logo.instructor_user_id')::uuid AND role = 'instructor' AND is_active = true) THEN
    v_missing := array_append(v_missing, 'instructor');
  END IF;
  IF cardinality(v_missing) > 0 THEN
    RAISE EXCEPTION 'BLOCKED: fixture profiles missing or invalid: %', array_to_string(v_missing, ', ');
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.app_settings'::regclass
      AND conname = 'app_settings_seasonal_logo_value_check'
  ) THEN
    RAISE EXCEPTION '0037 check constraint is missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'app_settings'
      AND policyname = 'app_settings_select_seasonal_logo_authenticated'
  ) THEN
    RAISE EXCEPTION '0037 seasonal authenticated SELECT policy is missing';
  END IF;
END $$;

-- Active Admin: seasonal_logo is readable.
SET LOCAL ROLE authenticated;
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', :'admin_user_id', 'role', 'authenticated')::text,
  true
);
DO $$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.app_settings WHERE key = 'seasonal_logo';
  IF v_count <> 1 THEN RAISE EXCEPTION 'FAIL: active Admin cannot read seasonal_logo'; END IF;
  UPDATE public.app_settings SET value = '"ramadan"'::jsonb WHERE key = 'seasonal_logo';
  GET DIAGNOSTICS v_count = ROW_COUNT;
  IF v_count <> 1 THEN RAISE EXCEPTION 'FAIL: active Admin cannot update seasonal_logo'; END IF;

  INSERT INTO public.app_settings(key, value)
  VALUES ('seasonal_logo_test_forbidden', '"normal"'::jsonb);
  GET DIAGNOSTICS v_count = ROW_COUNT;
  IF v_count <> 1 THEN RAISE EXCEPTION 'FAIL: active Admin INSERT probe did not succeed'; END IF;
  DELETE FROM public.app_settings WHERE key = 'seasonal_logo_test_forbidden';
  GET DIAGNOSTICS v_count = ROW_COUNT;
  IF v_count <> 1 THEN RAISE EXCEPTION 'FAIL: active Admin DELETE probe did not succeed'; END IF;
END $$;

-- The value constraint rejects all names outside the approved three.
DO $$
BEGIN
  BEGIN
    UPDATE public.app_settings
    SET value = '"unapproved"'::jsonb
    WHERE key = 'seasonal_logo';
    RAISE EXCEPTION 'FAIL: an unapproved seasonal logo value was accepted';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;
END $$;

-- Inactive Admin: no seasonal_logo row is visible.
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', :'inactive_admin_user_id', 'role', 'authenticated')::text,
  true
);
DO $$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.app_settings WHERE key = 'seasonal_logo';
  IF v_count <> 0 THEN RAISE EXCEPTION 'FAIL: inactive Admin can read seasonal_logo'; END IF;
  UPDATE public.app_settings SET value = '"eid"'::jsonb WHERE key = 'seasonal_logo';
  GET DIAGNOSTICS v_count = ROW_COUNT;
  IF v_count <> 0 THEN RAISE EXCEPTION 'FAIL: inactive Admin can update seasonal_logo'; END IF;
  BEGIN
    INSERT INTO public.app_settings(key, value)
    VALUES ('seasonal_logo_inactive_insert', '"normal"'::jsonb);
    RAISE EXCEPTION 'FAIL: inactive Admin can INSERT app_settings';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    DELETE FROM public.app_settings WHERE key = 'seasonal_logo';
    IF FOUND THEN RAISE EXCEPTION 'FAIL: inactive Admin can DELETE seasonal_logo'; END IF;
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END $$;

-- Other authenticated roles can read the logo name, but cannot update it.
SELECT set_config('request.jwt.claims', json_build_object('sub', :'main_user_id', 'role', 'authenticated')::text, true);
DO $$ DECLARE v_count integer; BEGIN IF (SELECT count(*) FROM public.app_settings WHERE key = 'seasonal_logo') <> 1 THEN RAISE EXCEPTION 'FAIL: main supervisor cannot read seasonal_logo'; END IF; UPDATE public.app_settings SET value = '"eid"'::jsonb WHERE key = 'seasonal_logo'; GET DIAGNOSTICS v_count = ROW_COUNT; IF v_count <> 0 THEN RAISE EXCEPTION 'FAIL: main supervisor can update seasonal_logo'; END IF; BEGIN INSERT INTO public.app_settings(key, value) VALUES ('main_forbidden_insert', '"normal"'::jsonb); RAISE EXCEPTION 'FAIL: main supervisor can INSERT app_settings'; EXCEPTION WHEN insufficient_privilege THEN NULL; END; BEGIN DELETE FROM public.app_settings WHERE key = 'seasonal_logo'; IF FOUND THEN RAISE EXCEPTION 'FAIL: main supervisor can DELETE seasonal_logo'; END IF; EXCEPTION WHEN insufficient_privilege THEN NULL; END; END $$;
SELECT set_config('request.jwt.claims', json_build_object('sub', :'secondary_user_id', 'role', 'authenticated')::text, true);
DO $$ DECLARE v_count integer; BEGIN IF (SELECT count(*) FROM public.app_settings WHERE key = 'seasonal_logo') <> 1 THEN RAISE EXCEPTION 'FAIL: secondary supervisor cannot read seasonal_logo'; END IF; UPDATE public.app_settings SET value = '"eid"'::jsonb WHERE key = 'seasonal_logo'; GET DIAGNOSTICS v_count = ROW_COUNT; IF v_count <> 0 THEN RAISE EXCEPTION 'FAIL: secondary supervisor can update seasonal_logo'; END IF; BEGIN INSERT INTO public.app_settings(key, value) VALUES ('secondary_forbidden_insert', '"normal"'::jsonb); RAISE EXCEPTION 'FAIL: secondary supervisor can INSERT app_settings'; EXCEPTION WHEN insufficient_privilege THEN NULL; END; BEGIN DELETE FROM public.app_settings WHERE key = 'seasonal_logo'; IF FOUND THEN RAISE EXCEPTION 'FAIL: secondary supervisor can DELETE seasonal_logo'; END IF; EXCEPTION WHEN insufficient_privilege THEN NULL; END; END $$;
SELECT set_config('request.jwt.claims', json_build_object('sub', :'instructor_user_id', 'role', 'authenticated')::text, true);
DO $$ DECLARE v_count integer; BEGIN IF (SELECT count(*) FROM public.app_settings WHERE key = 'seasonal_logo') <> 1 THEN RAISE EXCEPTION 'FAIL: instructor cannot read seasonal_logo'; END IF; UPDATE public.app_settings SET value = '"eid"'::jsonb WHERE key = 'seasonal_logo'; GET DIAGNOSTICS v_count = ROW_COUNT; IF v_count <> 0 THEN RAISE EXCEPTION 'FAIL: instructor can update seasonal_logo'; END IF; BEGIN INSERT INTO public.app_settings(key, value) VALUES ('instructor_forbidden_insert', '"normal"'::jsonb); RAISE EXCEPTION 'FAIL: instructor can INSERT app_settings'; EXCEPTION WHEN insufficient_privilege THEN NULL; END; BEGIN DELETE FROM public.app_settings WHERE key = 'seasonal_logo'; IF FOUND THEN RAISE EXCEPTION 'FAIL: instructor can DELETE seasonal_logo'; END IF; EXCEPTION WHEN insufficient_privilege THEN NULL; END; END $$;

-- Anonymous: seasonal_logo is not readable, while nonseasonal settings remain
-- publicly readable as they were before 0037.
SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
DO $$
DECLARE v_seasonal integer; v_other integer;
BEGIN
  SELECT count(*) FILTER (WHERE key = 'seasonal_logo'),
         count(*) FILTER (WHERE key IN ('maintenance_mode', 'contact_links', 'app_release'))
    INTO v_seasonal, v_other
    FROM public.app_settings;
  IF v_seasonal <> 0 THEN RAISE EXCEPTION 'FAIL: anon can read seasonal_logo'; END IF;
  IF v_other <> 3 THEN RAISE EXCEPTION 'FAIL: nonseasonal app_settings read behavior changed'; END IF;
  BEGIN
    UPDATE public.app_settings SET value = '"eid"'::jsonb WHERE key = 'seasonal_logo';
    IF FOUND THEN RAISE EXCEPTION 'FAIL: anon can update seasonal_logo'; END IF;
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END $$;

ROLLBACK;
