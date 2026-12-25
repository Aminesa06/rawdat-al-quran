-- ============================================================================
-- Test: save_memorization_with_rating RPC (within BEGIN ... ROLLBACK)
-- ============================================================================
BEGIN;

CREATE OR REPLACE FUNCTION pg_temp.fail_test_rating_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.id = 'f0000003-0000-4000-8000-000000000003'::uuid THEN
    RAISE EXCEPTION 'Simulated rating failure for atomicity test';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_temp_fail_rating_insert
  BEFORE INSERT OR UPDATE ON student_ratings
  FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_test_rating_insert();

DO $$
DECLARE
  v_admin_id UUID := 'a0000001-0000-4000-8000-000000000001';
  v_instructor_id UUID := 'a0000002-0000-4000-8000-000000000002';
  v_sec_sup_id UUID := 'a0000003-0000-4000-8000-000000000003';
  v_group_id UUID := 'b0000001-0000-4000-8000-000000000001';
  v_other_group_id UUID := 'b0000002-0000-4000-8000-000000000002';
  v_student_id UUID := 'c0000001-0000-4000-8000-000000000001';
  v_other_student_id UUID := 'c0000002-0000-4000-8000-000000000002';
  v_session_id UUID := 'd0000001-0000-4000-8000-000000000001';
  v_no_rating_session_id UUID := 'd0000002-0000-4000-8000-000000000002';
  v_open_session_id UUID := 'd0000003-0000-4000-8000-000000000003';
  v_ended_session_id UUID := 'd0000004-0000-4000-8000-000000000004';
  v_now_local TIMESTAMP := (now() AT TIME ZONE 'Africa/Algiers');
  v_open_start TIME := CASE
    WHEN (now() AT TIME ZONE 'Africa/Algiers')::time < TIME '00:10:00' THEN TIME '00:00:00'
    ELSE ((now() AT TIME ZONE 'Africa/Algiers') - interval '10 minutes')::time
  END;
  v_open_end TIME := CASE
    WHEN (now() AT TIME ZONE 'Africa/Algiers')::time >= TIME '23:10:00' THEN TIME '23:59:59'
    ELSE ((now() AT TIME ZONE 'Africa/Algiers') + interval '50 minutes')::time
  END;
  v_mem_count INTEGER;
  v_rat_count INTEGER;
  v_failed BOOLEAN;
BEGIN
  INSERT INTO auth.users (id, email)
  VALUES
    (v_admin_id, 'admin_mem_test@rawdat.local'),
    (v_instructor_id, 'inst_mem_test@rawdat.local'),
    (v_sec_sup_id, 'sec_mem_test@rawdat.local')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO profiles (id, username, full_name, role, is_active)
  VALUES
    (v_admin_id, 'admin_mem_test', 'Admin Test', 'admin', true),
    (v_instructor_id, 'inst_mem_test', 'Instructor Test', 'instructor', true),
    (v_sec_sup_id, 'sec_mem_test', 'Sec Sup Test', 'secondary_supervisor', true)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO groups (id, name, gender, secondary_supervisor_id)
  VALUES
    (v_group_id, 'فوج اختبار الحفظ', 'male', v_sec_sup_id),
    (v_other_group_id, 'فوج آخر', 'male', NULL)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO group_instructors (group_id, instructor_id, role_type)
  VALUES (v_group_id, v_instructor_id, 'primary')
  ON CONFLICT (group_id, instructor_id) DO NOTHING;

  INSERT INTO students (id, student_code, first_name, last_name, birth_date, guardian_name, guardian_phone, group_id)
  VALUES
    (v_student_id, 'STU-990001', 'أحمد', 'اختبار', '2015-01-01', 'ولي', '0550990001', v_group_id),
    (v_other_student_id, 'STU-990002', 'يوسف', 'اختبار', '2015-01-01', 'ولي', '0550990002', v_other_group_id)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO sessions (id, group_id, session_type, allowed_ops, session_date, start_time, end_time, created_by)
  VALUES
    (v_session_id, v_group_id, 'memorization', '{"attendance": true, "memorization": true, "rating": true}'::jsonb, CURRENT_DATE, '08:00:00', '10:00:00', v_admin_id),
    (v_no_rating_session_id, v_group_id, 'memorization', '{"attendance": true, "memorization": true, "rating": false}'::jsonb, CURRENT_DATE, '10:30:00', '12:00:00', v_admin_id),
    (v_open_session_id, v_group_id, 'memorization', '{"attendance": true, "memorization": true, "rating": true}'::jsonb, v_now_local::date, v_open_start, v_open_end, v_admin_id),
    (v_ended_session_id, v_group_id, 'memorization', '{"attendance": true, "memorization": true, "rating": true}'::jsonb, (v_now_local::date - 1), '08:00:00', '10:00:00', v_admin_id)
  ON CONFLICT (id) DO NOTHING;

  PERFORM set_config('request.jwt.claim.sub', v_admin_id::text, true);
  SET LOCAL ROLE authenticated;

  -- 1. Success: save memorization + rating
  PERFORM save_memorization_with_rating(
    'e0000001-0000-4000-8000-000000000001',
    'f0000001-0000-4000-8000-000000000001',
    v_session_id,
    v_student_id,
    114, 1, 6, 604, 5, 'ممتاز'
  );

  -- 2. Second memorization record for same student & session updates rating without duplicate
  PERFORM save_memorization_with_rating(
    'e0000002-0000-4000-8000-000000000002',
    'f0000002-0000-4000-8000-000000000002',
    v_session_id,
    v_student_id,
    113, 1, 5, 604, 4, 'جيد جداً'
  );

  SELECT count(*) INTO v_mem_count FROM memorization_records WHERE session_id = v_session_id AND student_id = v_student_id;
  SELECT count(*) INTO v_rat_count FROM student_ratings WHERE session_id = v_session_id AND student_id = v_student_id;
  IF v_mem_count <> 2 OR v_rat_count <> 1 THEN
    RAISE EXCEPTION 'FAIL: expected 2 memorization records and 1 rating, got % and %', v_mem_count, v_rat_count;
  END IF;

  -- 3. Atomicity: rating insert fails after memorization insert -> memorization must roll back
  v_failed := false;
  BEGIN
    PERFORM save_memorization_with_rating(
      'e0000003-0000-4000-8000-000000000003',
      'f0000003-0000-4000-8000-000000000003',
      v_session_id,
      v_student_id,
      112, 1, 4, 604, 5, 'اختبار الذرية'
    );
  EXCEPTION WHEN OTHERS THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: expected simulated rating failure';
  END IF;
  SELECT count(*) INTO v_mem_count
  FROM memorization_records
  WHERE id = 'e0000003-0000-4000-8000-000000000003';
  IF v_mem_count <> 0 THEN
    RAISE EXCEPTION 'FAIL: memorization record persisted despite rating failure';
  END IF;

  -- 4. Reject when rating is disabled in allowed_ops
  v_failed := false;
  BEGIN
    PERFORM save_memorization_with_rating(
      'e0000004-0000-4000-8000-000000000004',
      'f0000004-0000-4000-8000-000000000004',
      v_no_rating_session_id,
      v_student_id,
      112, 1, 4, 604, 5, NULL
    );
  EXCEPTION WHEN OTHERS THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: expected disabled rating op to be rejected';
  END IF;

  -- 5. Reject student from another group
  v_failed := false;
  BEGIN
    PERFORM save_memorization_with_rating(
      'e0000005-0000-4000-8000-000000000005',
      'f0000005-0000-4000-8000-000000000005',
      v_session_id,
      v_other_student_id,
      112, 1, 4, 604, 5, NULL
    );
  EXCEPTION WHEN OTHERS THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: expected student from another group to be rejected';
  END IF;

  -- 6. Instructor: allowed during open session, denied after session ends
  PERFORM set_config('request.jwt.claim.sub', v_instructor_id::text, true);
  PERFORM save_memorization_with_rating(
    'e0000006-0000-4000-8000-000000000006',
    'f0000006-0000-4000-8000-000000000006',
    v_open_session_id,
    v_student_id,
    112, 1, 4, 604, 5, NULL
  );

  v_failed := false;
  BEGIN
    PERFORM save_memorization_with_rating(
      'e0000007-0000-4000-8000-000000000007',
      'f0000007-0000-4000-8000-000000000007',
      v_ended_session_id,
      v_student_id,
      112, 1, 4, 604, 5, NULL
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: instructor must be denied after session ends';
  END IF;

  -- 7. Secondary supervisor: allowed after session ends with is_late_entry=true, denied during open session
  PERFORM set_config('request.jwt.claim.sub', v_sec_sup_id::text, true);
  PERFORM save_memorization_with_rating(
    'e0000008-0000-4000-8000-000000000008',
    'f0000008-0000-4000-8000-000000000008',
    v_ended_session_id,
    v_student_id,
    111, 1, 5, 603, 4, 'تصحيح متأخر', now(), true
  );

  v_failed := false;
  BEGIN
    PERFORM save_memorization_with_rating(
      'e0000009-0000-4000-8000-000000000009',
      'f0000009-0000-4000-8000-000000000009',
      v_open_session_id,
      v_student_id,
      111, 1, 5, 603, 4, NULL
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION 'FAIL: secondary supervisor must be denied during open session';
  END IF;
END $$;

ROLLBACK;
SELECT 'MEMORIZATION_WITH_RATING_TESTS_PASSED' AS result;
