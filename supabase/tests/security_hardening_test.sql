-- ============================================================================
-- Security hardening regression tests
--
-- Local/isolated PostgreSQL or Supabase test environment only. This file is
-- not executed by this remediation task and must not be pointed at production.
-- Run as a database owner in a disposable database after migrations.
-- ============================================================================

BEGIN;

DO $$
BEGIN
  IF to_regprocedure('public.transfer_student(uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION 'transfer_student RPC is missing';
  END IF;
  IF to_regprocedure('public.save_memorization_with_rating(uuid,uuid,uuid,uuid,integer,integer,integer,integer,integer,text,timestamptz,boolean)') IS NULL THEN
    RAISE EXCEPTION 'save_memorization_with_rating RPC is missing';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM information_schema.role_table_grants
    WHERE grantee = 'authenticated'
      AND table_schema = 'public'
      AND table_name IN ('memorization_records', 'student_ratings')
      AND privilege_type IN ('INSERT', 'UPDATE')
  ) THEN
    RAISE EXCEPTION 'Direct memorization/rating INSERT or UPDATE grants remain';
  END IF;
END $$;

DO $$
BEGIN
  IF 'monthly/school/report.pdf' !~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'
     OR 'monthly/group/report.pdf/extra' ~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'
     OR 'monthly//report.pdf' ~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'
     OR 'monthly/group/' ~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'
     OR 'other/school/report.pdf' ~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$' THEN
    RAISE EXCEPTION 'Reports Storage path validation is incorrect';
  END IF;
END $$;

DO $$
BEGIN
  IF has_column_privilege('authenticated', 'public.students', 'group_id', 'UPDATE') THEN
    RAISE EXCEPTION 'authenticated can still UPDATE students.group_id';
  END IF;
  IF NOT has_column_privilege('authenticated', 'public.students', 'first_name', 'UPDATE') THEN
    RAISE EXCEPTION 'authenticated cannot UPDATE the permitted first_name column';
  END IF;
  IF has_table_privilege('authenticated', 'public.memorization_records', 'INSERT')
     OR has_table_privilege('authenticated', 'public.memorization_records', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.memorization_records', 'DELETE')
     OR has_table_privilege('authenticated', 'public.student_ratings', 'INSERT')
     OR has_table_privilege('authenticated', 'public.student_ratings', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.student_ratings', 'DELETE') THEN
    RAISE EXCEPTION 'Direct memorization/rating table privileges remain';
  END IF;
  IF has_any_column_privilege('authenticated', 'public.memorization_records', 'INSERT')
     OR has_any_column_privilege('authenticated', 'public.memorization_records', 'UPDATE')
     OR has_any_column_privilege('authenticated', 'public.student_ratings', 'INSERT')
     OR has_any_column_privilege('authenticated', 'public.student_ratings', 'UPDATE') THEN
    RAISE EXCEPTION 'Direct memorization/rating column privileges remain';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM information_schema.column_privileges
    WHERE grantee IN ('public', 'anon', 'authenticated')
      AND table_schema = 'public'
      AND table_name IN ('memorization_records', 'student_ratings')
      AND privilege_type IN ('INSERT', 'UPDATE')
  ) THEN
    RAISE EXCEPTION 'Direct memorization/rating column grants remain';
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'reports_storage_select'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'reports_storage_insert_admin'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage' AND tablename = 'objects'
      AND policyname = 'reports_storage_delete_admin'
  ) THEN
    RAISE EXCEPTION 'Reports Storage policies are missing';
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM storage.buckets
    WHERE id = 'reports' AND name = 'reports' AND public = false
  ) THEN
    RAISE EXCEPTION 'reports bucket is not private';
  END IF;
END $$;

-- ---------------------------------------------------------------------------
-- Behavioral checks in an isolated transaction. The fixture is created as the
-- database owner, then all protected calls run as authenticated.
-- ---------------------------------------------------------------------------

INSERT INTO auth.users (id, email)
VALUES ('d9000001-0000-0000-0000-000000000001', 'hardening_admin@rawdat.local')
ON CONFLICT (id) DO NOTHING;

INSERT INTO auth.users (id, email)
VALUES ('d900000a-0000-0000-0000-00000000000a', 'hardening_other@rawdat.local')
ON CONFLICT (id) DO NOTHING;

INSERT INTO auth.users (id, email)
VALUES ('d900000b-0000-0000-0000-00000000000b', 'hardening_main@rawdat.local')
ON CONFLICT (id) DO NOTHING;

INSERT INTO auth.users (id, email)
VALUES
  ('d900000c-0000-0000-0000-00000000000c', 'hardening_secondary@rawdat.local'),
  ('d900000e-0000-0000-0000-00000000000e', 'hardening_instructor@rawdat.local')
ON CONFLICT (id) DO NOTHING;

INSERT INTO profiles (id, username, full_name, role, is_active)
VALUES ('d9000001-0000-0000-0000-000000000001', 'hardening_admin', 'Hardening Admin', 'admin', true)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, is_active = true;

INSERT INTO profiles (id, username, full_name, role, is_active)
VALUES ('d900000a-0000-0000-0000-00000000000a', 'hardening_other', 'Hardening Other', 'instructor', true)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, is_active = true;

INSERT INTO profiles (id, username, full_name, role, is_active)
VALUES ('d900000b-0000-0000-0000-00000000000b', 'hardening_main', 'Hardening Main', 'main_supervisor', true)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, is_active = true;

INSERT INTO profiles (id, username, full_name, role, is_active)
VALUES
  ('d900000c-0000-0000-0000-00000000000c', 'hardening_secondary', 'Hardening Secondary', 'secondary_supervisor', true),
  ('d900000e-0000-0000-0000-00000000000e', 'hardening_instructor', 'Hardening Instructor', 'instructor', true)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, is_active = true;

INSERT INTO groups (id, name, gender)
VALUES
  ('d9000002-0000-0000-0000-000000000002', '__hardening_group_a__', 'male'),
  ('d9000003-0000-0000-0000-000000000003', '__hardening_group_b__', 'male')
ON CONFLICT (id) DO NOTHING;

UPDATE groups
SET secondary_supervisor_id = 'd900000c-0000-0000-0000-00000000000c'
WHERE id = 'd9000002-0000-0000-0000-000000000002';

INSERT INTO group_instructors (group_id, instructor_id, role_type)
VALUES (
  'd9000002-0000-0000-0000-000000000002',
  'd900000e-0000-0000-0000-00000000000e',
  'primary'
)
ON CONFLICT (group_id, instructor_id) DO NOTHING;

INSERT INTO students (id, student_code, first_name, last_name, birth_date,
  guardian_name, guardian_phone, group_id)
VALUES ('d9000004-0000-0000-0000-000000000004', 'HARD-000001', 'اختبار', 'أمان',
  '2015-01-01', 'ولي', '0550112233', 'd9000002-0000-0000-0000-000000000002')
ON CONFLICT (id) DO NOTHING;

INSERT INTO sessions (id, group_id, session_type, allowed_ops, session_date,
  start_time, end_time, created_by)
VALUES ('d9000005-0000-0000-0000-000000000005',
  'd9000002-0000-0000-0000-000000000002', 'memorization',
  '{"attendance": true, "memorization": true, "rating": true}'::jsonb,
  CURRENT_DATE, '08:00', '10:00',
  'd9000001-0000-0000-0000-000000000001')
ON CONFLICT (id) DO NOTHING;

INSERT INTO sessions (id, group_id, session_type, allowed_ops, session_date,
  start_time, end_time, created_by)
VALUES ('d900000f-0000-0000-0000-00000000000f',
  'd9000002-0000-0000-0000-000000000002', 'memorization',
  '{"attendance": true, "memorization": true, "rating": true}'::jsonb,
  CURRENT_DATE, '10:00', '12:00',
  'd9000001-0000-0000-0000-000000000001')
ON CONFLICT (id) DO NOTHING;

-- Existing memorization without a paired rating: update must reject it.
INSERT INTO memorization_records(
  id, session_id, student_id, surah_number, ayah_from, ayah_to,
  page_number, recorded_by, recorded_at_device
) VALUES (
  'd9000010-0000-0000-0000-000000000010',
  'd900000f-0000-0000-0000-00000000000f',
  'd9000004-0000-0000-0000-000000000004',
  114, 1, 2, 604, 'd9000001-0000-0000-0000-000000000001', now()
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO student_notes (id, student_id, author_id, content)
VALUES ('d9000006-0000-0000-0000-000000000006',
  'd9000004-0000-0000-0000-000000000004',
  'd9000001-0000-0000-0000-000000000001', 'ملاحظة اختبار')
ON CONFLICT (id) DO NOTHING;

-- Owner-only failure injection for the atomic rollback assertion below.
CREATE OR REPLACE FUNCTION pg_temp.fail_hardening_rating_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.id = 'd9000012-0000-0000-0000-000000000012'::uuid THEN
    RAISE EXCEPTION 'Simulated rating failure for atomicity test';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_hardening_test_fail_rating
  BEFORE INSERT OR UPDATE ON public.student_ratings
  FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_hardening_rating_insert();

SET LOCAL ROLE authenticated;
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"d9000001-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);

DO $$
DECLARE
  v_failed BOOLEAN;
  v_transfer_actor UUID;
  v_transfer_count INTEGER;
  v_mem_count INTEGER;
  v_rating_count INTEGER;
BEGIN
  -- Ordinary student fields remain writable under the existing RLS scope.
  UPDATE public.students
  SET first_name = 'اختبار محدث'
  WHERE id = 'd9000004-0000-0000-0000-000000000004';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FAIL: permitted student field update was rejected';
  END IF;

  -- Main Supervisor retains school-wide access, but still cannot change the
  -- group through a direct table UPDATE because the column grant is absent.
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"d900000b-0000-0000-0000-00000000000b","role":"authenticated"}',
    true
  );
  v_failed := false;
  BEGIN
    UPDATE public.students
    SET group_id = 'd9000003-0000-0000-0000-000000000003'
    WHERE id = 'd9000004-0000-0000-0000-000000000004';
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: main supervisor changed group_id directly';
  END IF;

  -- Main Supervisor still has school-wide transfer access through the RPC.
  PERFORM public.transfer_student(
    'd9000004-0000-0000-0000-000000000004',
    'd9000003-0000-0000-0000-000000000003',
    'main supervisor transfer'
  );
  IF NOT EXISTS (
    SELECT 1 FROM public.students
    WHERE id = 'd9000004-0000-0000-0000-000000000004'
      AND group_id = 'd9000003-0000-0000-0000-000000000003'
  ) THEN
    RAISE EXCEPTION 'FAIL: Main Supervisor RPC transfer was rejected';
  END IF;

  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"d9000001-0000-0000-0000-000000000001","role":"authenticated"}',
    true
  );

  -- Direct group changes are rejected even for an admin.
  v_failed := false;
  BEGIN
    UPDATE public.students
    SET group_id = 'd9000003-0000-0000-0000-000000000003'
    WHERE id = 'd9000004-0000-0000-0000-000000000004';
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: direct students.group_id UPDATE was allowed';
  END IF;

  -- The approved transfer path works and records auth.uid(), not a caller ID.
  PERFORM public.transfer_student(
    'd9000004-0000-0000-0000-000000000004',
    'd9000002-0000-0000-0000-000000000002',
    'hardening transfer'
  );
  SELECT count(*) INTO v_transfer_count
  FROM public.student_transfers
  WHERE student_id = 'd9000004-0000-0000-0000-000000000004'
    AND from_group_id = 'd9000003-0000-0000-0000-000000000003'
    AND to_group_id = 'd9000002-0000-0000-0000-000000000002'
    AND notes = 'hardening transfer';
  IF v_transfer_count <> 1 THEN
    RAISE EXCEPTION
      'FAIL: expected exactly one matching transfer row, found %',
      v_transfer_count;
  END IF;

  SELECT transferred_by INTO v_transfer_actor
  FROM public.student_transfers
  WHERE student_id = 'd9000004-0000-0000-0000-000000000004'
    AND from_group_id = 'd9000003-0000-0000-0000-000000000003'
    AND to_group_id = 'd9000002-0000-0000-0000-000000000002'
    AND notes = 'hardening transfer';
  IF v_transfer_actor <> auth.uid() THEN
    RAISE EXCEPTION 'FAIL: transferred_by was not derived from auth.uid()';
  END IF;

  -- Composite RPC creates both records.
  PERFORM public.save_memorization_with_rating(
    'd9000007-0000-0000-0000-000000000007',
    'd9000008-0000-0000-0000-000000000008',
    'd9000005-0000-0000-0000-000000000005',
    'd9000004-0000-0000-0000-000000000004',
    114, 1, 6, 604, 5, 'اختبار', now(), false
  );
  SELECT count(*) INTO v_mem_count FROM public.memorization_records
  WHERE id = 'd9000007-0000-0000-0000-000000000007';
  SELECT count(*) INTO v_rating_count FROM public.student_ratings
  WHERE id = 'd9000008-0000-0000-0000-000000000008';
  IF v_mem_count <> 1 OR v_rating_count <> 1 THEN
    RAISE EXCEPTION 'FAIL: composite RPC did not create both records';
  END IF;

  -- Updating the same record also goes through the same composite RPC.
  PERFORM public.save_memorization_with_rating(
    'd9000007-0000-0000-0000-000000000007',
    'd9000008-0000-0000-0000-000000000008',
    'd9000005-0000-0000-0000-000000000005',
    'd9000004-0000-0000-0000-000000000004',
    113, 1, 5, 603, 4, 'تحديث ذري', now(), false
  );
  IF NOT EXISTS (
    SELECT 1 FROM public.memorization_records
    WHERE id = 'd9000007-0000-0000-0000-000000000007'
      AND surah_number = 113 AND page_number = 603
  ) OR NOT EXISTS (
    SELECT 1 FROM public.student_ratings
    WHERE id = 'd9000008-0000-0000-0000-000000000008'
      AND stars = 4 AND comment = 'تحديث ذري'
  ) THEN
    RAISE EXCEPTION 'FAIL: composite RPC did not update both records';
  END IF;

  -- An existing memorization without a paired rating cannot be upgraded by
  -- silently creating a new/default rating.
  v_failed := false;
  BEGIN
    PERFORM public.save_memorization_with_rating(
      'd9000010-0000-0000-0000-000000000010',
      'd9000011-0000-0000-0000-000000000011',
      'd900000f-0000-0000-0000-00000000000f',
      'd9000004-0000-0000-0000-000000000004',
      113, 1, 4, 603, 4, 'يجب أن يرفض', now(), false
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed OR EXISTS (
    SELECT 1 FROM public.student_ratings
    WHERE session_id = 'd900000f-0000-0000-0000-00000000000f'
      AND student_id = 'd9000004-0000-0000-0000-000000000004'
  ) THEN
    RAISE EXCEPTION 'FAIL: update created a missing paired rating';
  END IF;

  -- Direct insert/update is denied; the composite RPC is the write path.
  v_failed := false;
  BEGIN
    INSERT INTO public.memorization_records(
      id, session_id, student_id, surah_number, ayah_from, ayah_to,
      page_number, recorded_by, recorded_at_device
    ) VALUES (
      'd9000009-0000-0000-0000-000000000009',
      'd9000005-0000-0000-0000-000000000005',
      'd9000004-0000-0000-0000-000000000004', 114, 1, 2, 604,
      auth.uid(), now()
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: direct memorization INSERT was allowed';
  END IF;

  v_failed := false;
  BEGIN
    UPDATE public.student_ratings SET stars = 4
    WHERE id = 'd9000008-0000-0000-0000-000000000008';
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: direct rating UPDATE was allowed';
  END IF;

  v_failed := false;
  BEGIN
    DELETE FROM public.memorization_records
    WHERE id = 'd9000007-0000-0000-0000-000000000007';
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: direct memorization DELETE was allowed';
  END IF;

  v_failed := false;
  BEGIN
    DELETE FROM public.student_ratings
    WHERE id = 'd9000008-0000-0000-0000-000000000008';
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: direct rating DELETE was allowed';
  END IF;

  -- A failure after the memorization write must roll the memorization back.
  v_failed := false;
  BEGIN
    PERFORM public.save_memorization_with_rating(
      'd900000d-0000-0000-0000-00000000000d',
      'd9000012-0000-0000-0000-000000000012',
      'd9000005-0000-0000-0000-000000000005',
      'd9000004-0000-0000-0000-000000000004',
      112, 1, 4, 604, 5, 'rollback', now(), false
    );
  EXCEPTION WHEN OTHERS THEN
    v_failed := true;
  END;
  IF NOT v_failed OR EXISTS (
    SELECT 1 FROM public.memorization_records
    WHERE id = 'd900000d-0000-0000-0000-00000000000d'
  ) THEN
    RAISE EXCEPTION 'FAIL: composite RPC did not roll back after rating failure';
  END IF;

  -- Note author identity is immutable, while content updates remain a
  -- separate policy decision.
  v_failed := false;
  BEGIN
    UPDATE public.student_notes
    SET author_id = 'd900000a-0000-0000-0000-00000000000a'
    WHERE id = 'd9000006-0000-0000-0000-000000000006';
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: student note author_id was mutable';
  END IF;

  v_failed := false;
  BEGIN
    INSERT INTO public.student_notes(student_id, author_id, content)
    VALUES (
      'd9000004-0000-0000-0000-000000000004',
      'd900000a-0000-0000-0000-00000000000a',
      'هوية مزوّرة'
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: forged student note author was accepted';
  END IF;

  UPDATE public.student_notes
  SET content = 'محتوى محدث مشروع'
  WHERE id = 'd9000006-0000-0000-0000-000000000006';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'FAIL: permitted student note content update was rejected';
  END IF;
END $$;

DO $$
DECLARE
  v_failed BOOLEAN;
BEGIN
  -- Secondary Supervisor cannot cross into an unassigned target group.
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"d900000c-0000-0000-0000-00000000000c","role":"authenticated"}',
    true
  );
  v_failed := false;
  BEGIN
    PERFORM public.transfer_student(
      'd9000004-0000-0000-0000-000000000004',
      'd9000003-0000-0000-0000-000000000003'
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: secondary supervisor crossed group scope';
  END IF;

  -- Instructor cannot transfer at all.
  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"d900000e-0000-0000-0000-00000000000e","role":"authenticated"}',
    true
  );
  v_failed := false;
  BEGIN
    PERFORM public.transfer_student(
      'd9000004-0000-0000-0000-000000000004',
      'd9000003-0000-0000-0000-000000000003'
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: instructor transfer was allowed';
  END IF;

  PERFORM set_config(
    'request.jwt.claims',
    '{"sub":"d9000001-0000-0000-0000-000000000001","role":"authenticated"}',
    true
  );
END $$;

-- Inactive transfer is rejected by the RPC after the approved transfer back.
UPDATE public.students
SET is_active = false
WHERE id = 'd9000004-0000-0000-0000-000000000004';

DO $$
DECLARE
  v_failed BOOLEAN := false;
BEGIN
  BEGIN
    PERFORM public.transfer_student(
      'd9000004-0000-0000-0000-000000000004',
      'd9000003-0000-0000-0000-000000000003'
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: inactive student transfer was allowed';
  END IF;
END $$;

-- Storage object read/upload/delete behavior still requires a local Supabase
-- Storage/PostgREST environment; this PostgreSQL script only checks policy
-- existence, bucket privacy, and the exact path grammar.

DO $$
DECLARE
  insert_policy text;
BEGIN
  SELECT with_check
    INTO insert_policy
  FROM pg_policies
  WHERE schemaname = 'storage'
    AND tablename = 'objects'
    AND policyname = 'reports_storage_insert_admin'
    AND cmd = 'INSERT';

  IF insert_policy IS NULL THEN
    RAISE EXCEPTION 'reports_storage_insert_admin INSERT policy is missing';
  END IF;

  insert_policy := regexp_replace(insert_policy, '\s+', '', 'g');

  IF position('(g.id)::text' IN insert_policy) = 0
     OR position('split_part(objects.name' IN insert_policy) = 0
     OR position(',2)' IN insert_policy) = 0 THEN
    RAISE EXCEPTION 'reports_storage_insert_admin does not compare group id to the object path';
  END IF;

  IF position('split_part(g.name' IN insert_policy) > 0 THEN
    RAISE EXCEPTION 'reports_storage_insert_admin still compares against g.name';
  END IF;
END
$$;

ROLLBACK;
SELECT 'SECURITY_HARDENING_STATIC_ASSERTIONS_PASSED' AS result;

