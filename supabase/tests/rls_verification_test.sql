-- ============================================================================
-- اختبار عملي شامل لسياسات RLS وتداخل الحصص — مدرسة روضة القرآن
-- يُنفّذ داخل SQL Editor في Supabase (يستخدم BEGIN/ROLLBACK دون ترك أي بيانات).
-- ============================================================================

BEGIN;

-- لا تُمنح أي صلاحيات داخل الاختبار. يتم فحص امتيازات Migrations الفعلية
-- ثم فصل فشل privilege عن فشل RLS في الحالات التي تتطلب امتيازًا غير موجود.
DO $$
BEGIN
  IF NOT has_table_privilege('authenticated', 'public.students', 'SELECT')
     OR NOT has_column_privilege('authenticated', 'public.students', 'id', 'SELECT')
     OR NOT has_column_privilege('authenticated', 'public.students', 'group_id', 'SELECT') THEN
    RAISE EXCEPTION 'PRIVILEGE FAILURE: authenticated must be able to SELECT students';
  END IF;

  IF NOT has_table_privilege('authenticated', 'public.memorization_records', 'SELECT')
     OR NOT has_table_privilege('authenticated', 'public.student_ratings', 'SELECT') THEN
    RAISE EXCEPTION 'PRIVILEGE FAILURE: authenticated must be able to SELECT memorization/rating';
  END IF;

  IF has_column_privilege('authenticated', 'public.students', 'group_id', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.students', 'UPDATE') THEN
    RAISE EXCEPTION 'PRIVILEGE FAILURE: authenticated can UPDATE students';
  END IF;

  IF has_table_privilege('authenticated', 'public.memorization_records', 'INSERT')
     OR has_table_privilege('authenticated', 'public.memorization_records', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.memorization_records', 'DELETE')
     OR has_table_privilege('authenticated', 'public.student_ratings', 'INSERT')
     OR has_table_privilege('authenticated', 'public.student_ratings', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.student_ratings', 'DELETE') THEN
    RAISE EXCEPTION 'PRIVILEGE FAILURE: direct memorization/rating table DML remains granted';
  END IF;

  IF has_any_column_privilege('authenticated', 'public.memorization_records', 'INSERT')
     OR has_any_column_privilege('authenticated', 'public.memorization_records', 'UPDATE')
     OR has_any_column_privilege('authenticated', 'public.student_ratings', 'INSERT')
     OR has_any_column_privilege('authenticated', 'public.student_ratings', 'UPDATE')
     THEN
    RAISE EXCEPTION 'PRIVILEGE FAILURE: direct memorization/rating DML remains granted';
  END IF;

  -- سلوك DELETE المباشر مغطى في security_hardening_test.sql؛ هنا نثبت
  -- غياب امتياز DELETE على مستوى الجدول والأعمدة دون تكرار مسار حذف مدمر.
END $$;

-- 0. فحص مسبق: إيقاف الاختبار فوراً إذا كانت معرفات الاختبار موجودة مسبقاً
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM auth.users WHERE id IN (
      'a0000001-0000-0000-0000-000000000001',
      'a0000002-0000-0000-0000-000000000002',
      'a0000003-0000-0000-0000-000000000003',
      'a0000004-0000-0000-0000-000000000004',
      'a0000005-0000-0000-0000-000000000005'
    )
  ) OR EXISTS (
    SELECT 1 FROM groups WHERE id IN (
      'b0000001-0000-0000-0000-000000000001',
      'b0000002-0000-0000-0000-000000000002'
    )
  ) OR EXISTS (
    SELECT 1 FROM students WHERE id IN (
      'c0000001-0000-0000-0000-000000000001',
      'c0000002-0000-0000-0000-000000000002'
    )
  ) OR EXISTS (
    SELECT 1 FROM sessions WHERE id IN (
      'd0000001-0000-0000-0000-000000000001',
      'd0000002-0000-0000-0000-000000000002'
    )
  ) OR EXISTS (
    SELECT 1 FROM student_notes WHERE id = 'e0000001-0000-0000-0000-000000000001'
  ) OR EXISTS (
    SELECT 1 FROM sync_conflicts WHERE id = 'f0000001-0000-0000-0000-000000000001'
  ) THEN
    RAISE EXCEPTION 'ABORT: Test UUIDs already exist in database. Clean up before running.';
  END IF;

  -- فحص نافذة منتصف الليل بتوقيت الجزائر لمنع التفاف start_time / end_time
  IF (now() AT TIME ZONE 'Africa/Algiers')::time < TIME '00:10:00'
     OR (now() AT TIME ZONE 'Africa/Algiers')::time > TIME '23:09:59' THEN
    RAISE EXCEPTION 'ABORT: Too close to midnight (Africa/Algiers) for active session window; re-run outside 23:10-00:10.';
  END IF;
END $$;

-- 1. إعداد بيانات اختبار معزولة (UUIDs صالحة 0-9 و a-f فقط، بدون ON CONFLICT)
INSERT INTO auth.users (id, email) VALUES
  ('a0000001-0000-0000-0000-000000000001', 'rls_test_admin@rawdat.local'),
  ('a0000002-0000-0000-0000-000000000002', 'rls_test_main@rawdat.local'),
  ('a0000003-0000-0000-0000-000000000003', 'rls_test_sec@rawdat.local'),
  ('a0000004-0000-0000-0000-000000000004', 'rls_test_inst1@rawdat.local'),
  ('a0000005-0000-0000-0000-000000000005', 'rls_test_inst2@rawdat.local');

INSERT INTO profiles (id, username, full_name, role, is_active) VALUES
  ('a0000001-0000-0000-0000-000000000001', 'rls_test_admin', 'أدمن اختبار', 'admin', true),
  ('a0000002-0000-0000-0000-000000000002', 'rls_test_main', 'مشرف رئيسي اختبار', 'main_supervisor', true),
  ('a0000003-0000-0000-0000-000000000003', 'rls_test_sec', 'مشرف ثانوي اختبار', 'secondary_supervisor', true),
  ('a0000004-0000-0000-0000-000000000004', 'rls_test_inst1', 'مؤطر اختبار 1', 'instructor', true),
  ('a0000005-0000-0000-0000-000000000005', 'rls_test_inst2', 'مؤطر اختبار 2', 'instructor', true);

INSERT INTO groups (id, name, gender, secondary_supervisor_id) VALUES
  ('b0000001-0000-0000-0000-000000000001', '__rls_test_group_1__', 'male', 'a0000003-0000-0000-0000-000000000003'),
  ('b0000002-0000-0000-0000-000000000002', '__rls_test_group_2__', 'male', NULL);

INSERT INTO group_instructors (group_id, instructor_id, role_type) VALUES
  ('b0000001-0000-0000-0000-000000000001', 'a0000004-0000-0000-0000-000000000004', 'primary');

INSERT INTO students (id, first_name, last_name, birth_date, guardian_name, guardian_phone, group_id) VALUES
  ('c0000001-0000-0000-0000-000000000001', 'طالب', 'فوج 1', '2015-01-01', 'ولي 1', '0550112233', 'b0000001-0000-0000-0000-000000000001'),
  ('c0000002-0000-0000-0000-000000000002', 'طالب', 'فوج 2', '2015-01-01', 'ولي 2', '0550445566', 'b0000002-0000-0000-0000-000000000002');

-- حصة جارية الآن (بتوقيت الجزائر) وحصة منتهية
INSERT INTO sessions (id, group_id, session_type, session_date, start_time, end_time, created_by) VALUES
  (
    'd0000001-0000-0000-0000-000000000001',
    'b0000001-0000-0000-0000-000000000001',
    'memorization',
    ((now() AT TIME ZONE 'Africa/Algiers')::date),
    ((now() AT TIME ZONE 'Africa/Algiers')::time - INTERVAL '10 minutes'),
    ((now() AT TIME ZONE 'Africa/Algiers')::time + INTERVAL '50 minutes'),
    'a0000001-0000-0000-0000-000000000001'
  ),
  (
    'd0000002-0000-0000-0000-000000000002',
    'b0000001-0000-0000-0000-000000000001',
    'memorization',
    ((now() AT TIME ZONE 'Africa/Algiers')::date - INTERVAL '1 day')::date,
    '16:00',
    '17:00',
    'a0000001-0000-0000-0000-000000000001'
  );

INSERT INTO student_notes (id, student_id, author_id, content) VALUES
  ('e0000001-0000-0000-0000-000000000001', 'c0000001-0000-0000-0000-000000000001', 'a0000005-0000-0000-0000-000000000005', 'ملاحظة مؤطر آخر');

INSERT INTO sync_conflicts (id, table_name, record_id, local_payload, server_payload, reported_by) VALUES
  ('f0000001-0000-0000-0000-000000000001', 'attendance', 'c0000001-0000-0000-0000-000000000001', '{}'::jsonb, '{}'::jsonb, 'a0000004-0000-0000-0000-000000000004');

-- ============================================================================
-- 2. اختبارات دور المؤطّر (instructor 1)
-- ============================================================================
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"a0000004-0000-0000-0000-000000000004","role":"authenticated"}', true);

DO $$
DECLARE
  v_count INTEGER;
BEGIN
  -- يرى طلبة فوجه فقط
  SELECT count(*) INTO v_count FROM students WHERE id IN ('c0000001-0000-0000-0000-000000000001', 'c0000002-0000-0000-0000-000000000002');
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL: Instructor saw % test students instead of 1', v_count;
  END IF;

  -- تعديل حقل طالب عادي: نتحقق من column privilege قبل اعتبار النتيجة RLS.
  IF has_column_privilege('authenticated', 'public.students', 'first_name', 'UPDATE') THEN
    BEGIN
      UPDATE students SET first_name = 'تعديل غير مصرح'
      WHERE id = 'c0000001-0000-0000-0000-000000000001';
      IF FOUND THEN
        RAISE EXCEPTION 'FAIL: Instructor modified a student directly!';
      END IF;
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE NOTICE 'PASS (RLS): Instructor student update denied by policy';
    END;

  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): students.first_name UPDATE is not granted to authenticated';
  END IF;

  -- group_id يجب أن يبقى بلا column privilege؛ لذلك لا نخلط ذلك مع فشل RLS.
  IF has_column_privilege('authenticated', 'public.students', 'group_id', 'UPDATE') THEN
    BEGIN
      UPDATE students SET group_id = 'b0000002-0000-0000-0000-000000000002'
      WHERE id = 'c0000001-0000-0000-0000-000000000001';
      IF FOUND THEN
        RAISE EXCEPTION 'FAIL: Instructor changed students.group_id directly!';
      END IF;
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE NOTICE 'PASS (RLS): Instructor group_id update denied by policy';
    END;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): students.group_id UPDATE is not granted to authenticated';
  END IF;

  IF has_table_privilege('authenticated', 'public.groups', 'UPDATE') THEN
    BEGIN
      UPDATE groups SET name = 'تعديل غير مصرح'
      WHERE id = 'b0000001-0000-0000-0000-000000000001';
      IF FOUND THEN
        RAISE EXCEPTION 'FAIL: Instructor modified a group directly!';
      END IF;
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE NOTICE 'PASS (RLS): Instructor group update denied by policy';
    END;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): groups UPDATE is not granted to authenticated';
  END IF;

  -- لا يرى تعارضات المزامنة
  SELECT count(*) INTO v_count FROM sync_conflicts;
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL: Instructor was able to read sync_conflicts';
  END IF;

  -- محاولة ترقية النفس إلى admin. لا نخلط غياب privilege مع اختبار RLS.
  IF has_table_privilege('authenticated', 'public.profiles', 'UPDATE') THEN
    BEGIN
      UPDATE profiles SET role = 'admin' WHERE id = 'a0000004-0000-0000-0000-000000000004';
      IF FOUND THEN
        RAISE EXCEPTION 'FAIL: Instructor was able to escalate role to admin!';
      END IF;
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE NOTICE 'PASS (RLS): Instructor role escalation denied by policy';
    END;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): profiles UPDATE is not granted to authenticated';
  END IF;

  -- محاولة تعديل ملاحظة مؤطر آخر
  IF has_table_privilege('authenticated', 'public.student_notes', 'UPDATE') THEN
    BEGIN
      UPDATE student_notes SET content = 'تعديل غير مصرح' WHERE id = 'e0000001-0000-0000-0000-000000000001';
      IF FOUND THEN
        RAISE EXCEPTION 'FAIL: Instructor modified another instructor note!';
      END IF;
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE NOTICE 'PASS (RLS): Instructor note update denied by policy';
    END;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): student_notes UPDATE is not granted to authenticated';
  END IF;

  -- محاولة ربط طالب من فوج 2 بحصة فوج 1
  IF has_table_privilege('authenticated', 'public.attendance', 'INSERT') THEN
    BEGIN
      INSERT INTO attendance (session_id, student_id, status, recorded_by, recorded_at_device)
      VALUES ('d0000001-0000-0000-0000-000000000001', 'c0000002-0000-0000-0000-000000000002', 'present', 'a0000004-0000-0000-0000-000000000004', now());
      RAISE EXCEPTION 'FAIL: Cross-group attendance insert succeeded!';
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE NOTICE 'PASS (RLS): Instructor cross-group attendance denied by policy';
    END;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): attendance INSERT is not granted to authenticated';
  END IF;
END $$;

-- ============================================================================
-- 3. اختبارات دور المشرف الثانوي (secondary_supervisor)
-- ============================================================================
SELECT set_config('request.jwt.claims', '{"sub":"a0000003-0000-0000-0000-000000000003","role":"authenticated"}', true);

DO $$
DECLARE
  v_count INTEGER;
BEGIN
  -- يرى طلبة فوجه فقط
  SELECT count(*) INTO v_count FROM students WHERE id IN ('c0000001-0000-0000-0000-000000000001', 'c0000002-0000-0000-0000-000000000002');
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL: Secondary supervisor saw % test students instead of 1', v_count;
  END IF;

  SELECT count(*) INTO v_count
  FROM students
  WHERE id = 'c0000002-0000-0000-0000-000000000002';
  IF v_count <> 0 THEN
    RAISE EXCEPTION 'FAIL: Secondary supervisor read a student outside scope';
  END IF;

  IF has_column_privilege('authenticated', 'public.students', 'first_name', 'UPDATE') THEN
    BEGIN
      UPDATE students SET first_name = 'تعديل خارج النطاق'
      WHERE id = 'c0000002-0000-0000-0000-000000000002';
      IF FOUND THEN
        RAISE EXCEPTION 'FAIL: Secondary supervisor modified an out-of-scope student!';
      END IF;
      SELECT count(*) INTO v_count
      FROM students
      WHERE id = 'c0000002-0000-0000-0000-000000000002';
      IF v_count <> 0 THEN
        RAISE EXCEPTION 'FAIL: Out-of-scope student became visible after denied UPDATE';
      END IF;
      RAISE NOTICE 'PASS (RLS): Secondary out-of-scope student UPDATE changed no row';
    EXCEPTION WHEN insufficient_privilege THEN
      SELECT count(*) INTO v_count
      FROM students
      WHERE id = 'c0000002-0000-0000-0000-000000000002';
      IF v_count <> 0 THEN
        RAISE EXCEPTION 'FAIL: Out-of-scope student became visible after denied UPDATE';
      END IF;
      RAISE NOTICE 'PASS (RLS): Secondary out-of-scope student update denied by policy';
    END;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): students.first_name UPDATE is not granted to authenticated';
  END IF;

  -- ممنوع من نشر إعلان لكل المدرسة
  IF has_table_privilege('authenticated', 'public.announcements', 'INSERT') THEN
    BEGIN
      INSERT INTO announcements (title, body, target_scope, expires_at, created_by)
      VALUES ('إعلان عام', 'نص', 'all', now() + INTERVAL '1 day', 'a0000003-0000-0000-0000-000000000003');
      RAISE EXCEPTION 'FAIL: Secondary supervisor published school-wide announcement!';
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE NOTICE 'PASS (RLS): Secondary school-wide announcement denied by policy';
    END;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): announcements INSERT is not granted to authenticated';
  END IF;

  -- ممنوع من إنشاء نشاط لفوج غير مسند إليه
  IF has_table_privilege('authenticated', 'public.school_activities', 'INSERT') THEN
    BEGIN
      INSERT INTO school_activities (title, activity_type, activity_date, target_group_ids, created_by)
      VALUES ('نشاط', 'رحلة', current_date, ARRAY['b0000002-0000-0000-0000-000000000002'::uuid], 'a0000003-0000-0000-0000-000000000003');
      RAISE EXCEPTION 'FAIL: Secondary supervisor created activity for unassigned group!';
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE NOTICE 'PASS (RLS): Secondary cross-group activity denied by policy';
    END;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): school_activities INSERT is not granted to authenticated';
  END IF;

  -- ممنوع من تسجيل الحضور أثناء جريان الحصة
  IF has_table_privilege('authenticated', 'public.attendance', 'INSERT') THEN
    BEGIN
      INSERT INTO attendance (session_id, student_id, status, recorded_by, recorded_at_device)
      VALUES ('d0000001-0000-0000-0000-000000000001', 'c0000001-0000-0000-0000-000000000001', 'present', 'a0000003-0000-0000-0000-000000000003', now());
      RAISE EXCEPTION 'FAIL: Secondary supervisor inserted attendance during active session!';
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE NOTICE 'PASS (RLS): Secondary active-session attendance denied by policy';
    END;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): attendance INSERT is not granted to authenticated';
  END IF;

  -- التسجيل والتعديل المركب فقط؛ لا كتابة مباشرة للتقييم.
  PERFORM public.save_memorization_with_rating(
    'd0000006-0000-0000-0000-000000000006',
    'e0000006-0000-0000-0000-000000000006',
    'd0000002-0000-0000-0000-000000000002',
    'c0000001-0000-0000-0000-000000000001',
    114, 1, 6, 604, 5, 'تسجيل مشرف ثانوي', now(), true
  );

  PERFORM public.save_memorization_with_rating(
    'd0000006-0000-0000-0000-000000000006',
    'e0000006-0000-0000-0000-000000000006',
    'd0000002-0000-0000-0000-000000000002',
    'c0000001-0000-0000-0000-000000000001',
    113, 1, 5, 603, 4, 'تعديل مشرف ثانوي', now(), true
  );

  IF NOT EXISTS (
    SELECT 1 FROM student_ratings
    WHERE session_id = 'd0000002-0000-0000-0000-000000000002'
      AND student_id = 'c0000001-0000-0000-0000-000000000001'
      AND stars = 4
  ) THEN
    RAISE EXCEPTION 'FAIL: composite rating update did not persist';
  END IF;
END $$;

-- ============================================================================
-- 4. اختبارات دور المشرف الرئيسي (main_supervisor)
-- ============================================================================
SELECT set_config('request.jwt.claims', '{"sub":"a0000002-0000-0000-0000-000000000002","role":"authenticated"}', true);

DO $$
DECLARE
  v_count INTEGER;
BEGIN
  -- ممنوع من ترقية مستخدم إلى admin
  IF has_table_privilege('authenticated', 'public.profiles', 'UPDATE') THEN
    BEGIN
      UPDATE profiles SET role = 'admin' WHERE id = 'a0000004-0000-0000-0000-000000000004';
      IF FOUND THEN
        RAISE EXCEPTION 'FAIL: Main supervisor promoted user to admin!';
      END IF;
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE NOTICE 'PASS (RLS): Main supervisor role escalation denied by policy';
    END;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): profiles UPDATE is not granted to authenticated';
  END IF;

  -- Main Supervisor has school-wide visibility, not only one assigned group.
  SELECT count(*) INTO v_count
  FROM students
  WHERE id IN (
    'c0000001-0000-0000-0000-000000000001',
    'c0000002-0000-0000-0000-000000000002'
  );
  IF v_count <> 2 THEN
    RAISE EXCEPTION 'FAIL: Main supervisor saw % students instead of 2', v_count;
  END IF;

  -- مسموح له حسم تعارضات المزامنة إذا كان الامتياز موجودًا.
  IF has_table_privilege('authenticated', 'public.sync_conflicts', 'UPDATE') THEN
    UPDATE sync_conflicts
    SET status = 'resolved', resolution_choice = 'server', resolved_by = 'a0000002-0000-0000-0000-000000000002', resolved_at = now()
    WHERE id = 'f0000001-0000-0000-0000-000000000001';
    IF NOT FOUND THEN
      RAISE EXCEPTION 'FAIL: Main supervisor could not resolve sync_conflicts';
    END IF;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): sync_conflicts UPDATE is not granted to authenticated';
  END IF;
END $$;

-- ============================================================================
-- 5. اختبارات دور الأدمن (admin) + منع تداخل الحصص
-- ============================================================================
SELECT set_config('request.jwt.claims', '{"sub":"a0000001-0000-0000-0000-000000000001","role":"authenticated"}', true);

DO $$
BEGIN
  -- مسموح للأدمن إدارة النسخ الاحتياطي
  IF has_table_privilege('authenticated', 'public.backups', 'INSERT') THEN
    INSERT INTO backups (storage_path, status, size_bytes, created_by)
    VALUES ('backups/test.json', 'success', 1024, 'a0000001-0000-0000-0000-000000000001');
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): backups INSERT is not granted to authenticated';
  END IF;

  -- المسار المسموح للأدمن هو العملية المركبة للحفظ والتقييم.
  PERFORM public.save_memorization_with_rating(
    'd0000007-0000-0000-0000-000000000007',
    'e0000007-0000-0000-0000-000000000007',
    'd0000001-0000-0000-0000-000000000001',
    'c0000001-0000-0000-0000-000000000001',
    114, 1, 6, 604, 5, 'حفظ أدمن مركب', now(), false
  );
  IF NOT EXISTS (
    SELECT 1 FROM memorization_records
    WHERE id = 'd0000007-0000-0000-0000-000000000007'
  ) OR NOT EXISTS (
    SELECT 1 FROM student_ratings
    WHERE id = 'e0000007-0000-0000-0000-000000000007'
  ) THEN
    RAISE EXCEPTION 'FAIL: Admin composite memorization/rating write failed';
  END IF;

  -- منع الكتابة المباشرة للحفظ حتى للأدمن.
  BEGIN
    INSERT INTO memorization_records (session_id, student_id, surah_number, ayah_from, ayah_to, page_number, recorded_by, recorded_at_device)
    VALUES ('d0000001-0000-0000-0000-000000000001', 'c0000002-0000-0000-0000-000000000002', 114, 1, 6, 604, 'a0000001-0000-0000-0000-000000000001', now());
    RAISE EXCEPTION 'FAIL: Direct memorization INSERT succeeded!';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL; -- PASS
  END;

  -- ومنع التعديل المباشر للتقييم.
  BEGIN
    UPDATE student_ratings
    SET stars = 1
    WHERE id = 'e0000007-0000-0000-0000-000000000007';
    RAISE EXCEPTION 'FAIL: Direct rating UPDATE succeeded!';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL; -- PASS
  END;

  -- منع تداخل حصتين في الفوج نفسه (Exclusion Constraint)
  IF has_table_privilege('authenticated', 'public.sessions', 'INSERT') THEN
    BEGIN
      INSERT INTO sessions (group_id, session_type, session_date, start_time, end_time, created_by)
      VALUES (
        'b0000001-0000-0000-0000-000000000001',
        'activity',
        ((now() AT TIME ZONE 'Africa/Algiers')::date - INTERVAL '1 day')::date,
        '16:30',
        '17:30',
        'a0000001-0000-0000-0000-000000000001'
      );
      RAISE EXCEPTION 'FAIL: Overlapping session was allowed!';
    EXCEPTION WHEN exclusion_violation THEN
      NULL; -- PASS
    END;
  ELSE
    RAISE NOTICE 'NOT RUN (PRIVILEGE): sessions INSERT is not granted to authenticated';
  END IF;
END $$;

ROLLBACK;

SELECT 'RLS_VERIFICATION_TESTS_PASSED' AS result;
