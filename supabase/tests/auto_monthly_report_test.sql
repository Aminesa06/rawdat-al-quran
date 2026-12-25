-- ============================================================================
-- Test: Auto Monthly Report Generation & Notifications (within BEGIN ... ROLLBACK)
-- ============================================================================
BEGIN;

DO $$
DECLARE
  v_admin_id UUID := 'a0000011-0000-4000-8000-000000000001';
  v_main_sup_id UUID := 'a0000012-0000-4000-8000-000000000002';
  v_sec_sup_id UUID := 'a0000013-0000-4000-8000-000000000003';
  v_inst_id UUID := 'a0000014-0000-4000-8000-000000000004';
  v_group_1 UUID := 'b0000011-0000-4000-8000-000000000001';
  v_group_2 UUID := 'b0000012-0000-4000-8000-000000000002';
  v_stu_1 UUID := 'c0000011-0000-4000-8000-000000000001';
  v_stu_2 UUID := 'c0000012-0000-4000-8000-000000000002';
  v_stu_inactive UUID := 'c0000013-0000-4000-8000-000000000003';
  v_stu_deleted UUID := 'c0000014-0000-4000-8000-000000000004';
  v_sess_1 UUID := 'd0000011-0000-4000-8000-000000000001';
  v_sess_no_att UUID := 'd0000012-0000-4000-8000-000000000002';
  v_algiers_now TIMESTAMP := (now() AT TIME ZONE 'Africa/Algiers');
  v_prev_month_date DATE := (date_trunc('month', v_algiers_now) - interval '1 month')::date;
  v_report_id_1 UUID;
  v_report_id_2 UUID;
  v_notif_count INTEGER;
  v_other_notif_count INTEGER;
  v_summary JSONB;
  v_storage_path TEXT;
  v_g2_att TEXT;
  v_stu1_ayahs INTEGER;
BEGIN
  INSERT INTO auth.users (id, email)
  VALUES
    (v_admin_id, 'auto_admin@rawdat.local'),
    (v_main_sup_id, 'auto_main@rawdat.local'),
    (v_sec_sup_id, 'auto_sec@rawdat.local'),
    (v_inst_id, 'auto_inst@rawdat.local')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO profiles (id, username, full_name, role, is_active)
  VALUES
    (v_admin_id, 'auto_admin', 'أدمن', 'admin', true),
    (v_main_sup_id, 'auto_main', 'مشرف رئيسي', 'main_supervisor', true),
    (v_sec_sup_id, 'auto_sec', 'مشرف ثانوي', 'secondary_supervisor', true),
    (v_inst_id, 'auto_inst', 'مؤطر', 'instructor', true)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO groups (id, name, gender)
  VALUES
    (v_group_1, 'فوج 1', 'male'),
    (v_group_2, 'فوج 2', 'male')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO students (id, student_code, first_name, last_name, birth_date, guardian_name, guardian_phone, group_id, is_active, deleted_at)
  VALUES
    (v_stu_1, 'STU-980001', 'أحمد', 'علي', '2015-01-01', 'ولي', '0550980001', v_group_1, true, NULL),
    (v_stu_2, 'STU-980002', 'يوسف', 'سعيد', '2015-01-01', 'ولي', '0550980002', v_group_1, true, NULL),
    (v_stu_inactive, 'STU-980003', 'عمر', 'خالد', '2015-01-01', 'ولي', '0550980003', v_group_2, false, NULL),
    (v_stu_deleted, 'STU-980004', 'محذوف', 'طالب', '2015-01-01', 'ولي', '0550980004', v_group_1, true, now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO sessions (id, group_id, session_type, allowed_ops, session_date, start_time, end_time, created_by)
  VALUES
    (v_sess_1, v_group_1, 'memorization', '{"attendance": true, "memorization": true, "rating": true}'::jsonb, v_prev_month_date, '08:00:00', '10:00:00', v_admin_id),
    (v_sess_no_att, v_group_2, 'activity', '{"attendance": false, "memorization": false, "rating": false}'::jsonb, v_prev_month_date, '10:00:00', '11:00:00', v_admin_id)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO attendance (id, session_id, student_id, status, source, recorded_by, recorded_at_device)
  VALUES
    ('e0000011-0000-4000-8000-000000000001', v_sess_1, v_stu_1, 'present', 'manual', v_admin_id, now()),
    ('e0000012-0000-4000-8000-000000000002', v_sess_1, v_stu_2, 'absent', 'manual', v_admin_id, now()),
    ('e0000013-0000-4000-8000-000000000003', v_sess_no_att, v_stu_inactive, 'absent', 'manual', v_admin_id, now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO memorization_records (id, session_id, student_id, surah_number, ayah_from, ayah_to, page_number, recorded_by, recorded_at_device)
  VALUES
    ('f0000011-0000-4000-8000-000000000001', v_sess_1, v_stu_1, 114, 1, 6, 604, v_admin_id, now()),
    ('f0000012-0000-4000-8000-000000000002', v_sess_1, v_stu_2, 114, 1, 6, 604, v_admin_id, now()),
    ('f0000013-0000-4000-8000-000000000003', v_sess_1, v_stu_1, 1, 1, 7, 1, v_admin_id, now()),
    ('f0000014-0000-4000-8000-000000000004', v_sess_1, v_stu_deleted, 114, 1, 6, 604, v_admin_id, now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO student_ratings (id, session_id, student_id, stars, rated_by, recorded_at_device)
  VALUES
    ('10000011-0000-4000-8000-000000000001', v_sess_1, v_stu_1, 5, v_admin_id, now()),
    ('10000012-0000-4000-8000-000000000002', v_sess_1, v_stu_2, 4, v_admin_id, now())
  ON CONFLICT (id) DO NOTHING;

  -- 1. Generate auto monthly report
  v_report_id_1 := public.generate_auto_monthly_report();
  IF v_report_id_1 IS NULL THEN
    RAISE EXCEPTION 'FAIL: generate_auto_monthly_report returned NULL';
  END IF;

  -- 2. Re-running returns the same report without duplicating
  v_report_id_2 := public.generate_auto_monthly_report();
  IF v_report_id_2 <> v_report_id_1 THEN
    RAISE EXCEPTION 'FAIL: duplicate auto monthly report created';
  END IF;

  SELECT summary_data INTO v_summary FROM public.reports WHERE id = v_report_id_1;
  IF (v_summary->>'total_students')::integer <> 3 THEN
    RAISE EXCEPTION 'FAIL: expected total_students = 3, got %', v_summary->>'total_students';
  END IF;
  IF (v_summary->>'active_students')::integer <> 2 THEN
    RAISE EXCEPTION 'FAIL: expected active_students = 2, got %', v_summary->>'active_students';
  END IF;
  IF (v_summary->>'total_memorized_ayahs')::integer <> 12 THEN
    RAISE EXCEPTION 'FAIL: expected total_memorized_ayahs = 12, got %', v_summary->>'total_memorized_ayahs';
  END IF;
  IF (v_summary->>'overall_attendance_rate')::double precision <> 0.5 THEN
    RAISE EXCEPTION 'FAIL: expected overall_attendance_rate = 0.5, got %', v_summary->>'overall_attendance_rate';
  END IF;

  SELECT elem->>'attendance_rate' INTO v_g2_att
  FROM jsonb_array_elements(v_summary->'groups') elem
  WHERE elem->>'group_id' = v_group_2::text;
  IF v_g2_att IS NOT NULL THEN
    RAISE EXCEPTION 'FAIL: expected group 2 attendance_rate to be NULL, got %', v_g2_att;
  END IF;

  SELECT (elem->>'memorized_ayahs')::integer INTO v_stu1_ayahs
  FROM jsonb_array_elements(v_summary->'students_by_progress') elem
  WHERE elem->>'student_id' = v_stu_1::text;
  IF v_stu1_ayahs <> 6 THEN
    RAISE EXCEPTION 'FAIL: expected student 1 memorized_ayahs = 6, got %', v_stu1_ayahs;
  END IF;

  IF (
    SELECT (elem->>'total_memorized_ayahs')::integer
    FROM jsonb_array_elements(v_summary->'groups') elem
    WHERE elem->>'group_id' = v_group_1::text
  ) <> 12 THEN
    RAISE EXCEPTION 'FAIL: expected group 1 total_memorized_ayahs = 12 (excluding deleted student)';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(v_summary->'students_by_progress') elem
    WHERE elem->>'student_id' = v_stu_deleted::text
  ) THEN
    RAISE EXCEPTION 'FAIL: deleted student must not appear in students_by_progress';
  END IF;

  -- 3. No notifications sent before finalize
  SELECT count(*) INTO v_notif_count
  FROM public.notifications
  WHERE reference_id = v_report_id_1 AND type = 'monthly_report_ready';
  IF v_notif_count <> 0 THEN
    RAISE EXCEPTION 'FAIL: notifications sent before finalize';
  END IF;

  -- 4. Finalize updates storage_path and notifies active admin & main_supervisor only
  PERFORM public.finalize_auto_monthly_report(v_report_id_1, 'monthly/school/auto_test.pdf');
  PERFORM public.finalize_auto_monthly_report(v_report_id_1, 'monthly/school/auto_test.pdf');

  SELECT storage_path INTO v_storage_path FROM public.reports WHERE id = v_report_id_1;
  IF v_storage_path <> 'monthly/school/auto_test.pdf' THEN
    RAISE EXCEPTION 'FAIL: storage_path not updated';
  END IF;

  SELECT count(*) INTO v_notif_count
  FROM public.notifications
  WHERE reference_id = v_report_id_1
    AND type = 'monthly_report_ready'
    AND user_id IN (v_admin_id, v_main_sup_id);
  IF v_notif_count <> 2 THEN
    RAISE EXCEPTION 'FAIL: expected 2 notifications (admin + main_supervisor), got %', v_notif_count;
  END IF;

  SELECT count(*) INTO v_other_notif_count
  FROM public.notifications
  WHERE reference_id = v_report_id_1
    AND type = 'monthly_report_ready'
    AND user_id IN (v_sec_sup_id, v_inst_id);
  IF v_other_notif_count <> 0 THEN
    RAISE EXCEPTION 'FAIL: secondary_supervisor or instructor should not be notified';
  END IF;

  -- 5. Verify authenticated & anon do not have EXECUTE privilege
  IF has_function_privilege('authenticated', 'public.generate_auto_monthly_report()', 'EXECUTE')
     OR has_function_privilege('anon', 'public.generate_auto_monthly_report()', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: authenticated/anon must not have EXECUTE on generate_auto_monthly_report';
  END IF;

  IF has_function_privilege('authenticated', 'public.finalize_auto_monthly_report(uuid, text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.finalize_auto_monthly_report(uuid, text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: authenticated/anon must not have EXECUTE on finalize_auto_monthly_report';
  END IF;
END $$;

ROLLBACK;
SELECT 'AUTO_MONTHLY_REPORT_TESTS_PASSED' AS result;
