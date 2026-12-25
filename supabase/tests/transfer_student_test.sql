-- ============================================================================
-- اختبار عملي لدالة transfer_student الذرية — مدرسة روضة القرآن
-- يُنفّذ داخل SQL Editor في Supabase (يستخدم BEGIN/ROLLBACK).
-- ============================================================================

BEGIN;

GRANT USAGE ON SCHEMA public TO authenticated;
GRANT SELECT ON public.students, public.student_transfers TO authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('a1000001-0000-0000-0000-000000000001', 'tr_admin@rawdat.local'),
  ('a1000002-0000-0000-0000-000000000002', 'tr_main@rawdat.local'),
  ('a1000003-0000-0000-0000-000000000003', 'tr_sec@rawdat.local'),
  ('a1000004-0000-0000-0000-000000000004', 'tr_inst@rawdat.local');

INSERT INTO profiles (id, username, full_name, role, is_active) VALUES
  ('a1000001-0000-0000-0000-000000000001', 'tr_admin', 'أدمن', 'admin', true),
  ('a1000002-0000-0000-0000-000000000002', 'tr_main', 'مشرف رئيسي', 'main_supervisor', true),
  ('a1000003-0000-0000-0000-000000000003', 'tr_sec', 'مشرف ثانوي', 'secondary_supervisor', true),
  ('a1000004-0000-0000-0000-000000000004', 'tr_inst', 'مؤطر', 'instructor', true);

INSERT INTO groups (id, name, gender, secondary_supervisor_id) VALUES
  ('b1000001-0000-0000-0000-000000000001', '__tr_g1__', 'male', 'a1000003-0000-0000-0000-000000000003'),
  ('b1000002-0000-0000-0000-000000000002', '__tr_g2__', 'male', 'a1000003-0000-0000-0000-000000000003'),
  ('b1000003-0000-0000-0000-000000000003', '__tr_g3__', 'male', NULL);

INSERT INTO students (id, first_name, last_name, birth_date, guardian_name, guardian_phone, group_id) VALUES
  ('c1000001-0000-0000-0000-000000000001', 'طالب', 'نقل', '2015-01-01', 'ولي', '0550112233', 'b1000001-0000-0000-0000-000000000001'),
  ('c1000002-0000-0000-0000-000000000002', 'طالب', 'غير مسند', '2015-01-01', 'ولي', '0550112244', 'b1000003-0000-0000-0000-000000000003'),
  ('c1000003-0000-0000-0000-000000000003', 'طالب', 'غير نشط', '2015-01-01', 'ولي', '0550112255', 'b1000001-0000-0000-0000-000000000001');

UPDATE public.students
SET is_active = false
WHERE id = 'c1000003-0000-0000-0000-000000000003';

SET LOCAL ROLE authenticated;

-- 1. رفض المؤطر
SELECT set_config('request.jwt.claims', '{"sub":"a1000004-0000-0000-0000-000000000004","role":"authenticated"}', true);
DO $$
BEGIN
  PERFORM public.transfer_student('c1000001-0000-0000-0000-000000000001', 'b1000002-0000-0000-0000-000000000002');
  RAISE EXCEPTION 'FAIL: Instructor was allowed to transfer student';
EXCEPTION WHEN insufficient_privilege THEN NULL;
END $$;

-- 2ج. رفض نقل طالب غير نشط حتى داخل نطاق المشرف الثانوي
DO $$
DECLARE
  v_denied BOOLEAN := false;
BEGIN
  BEGIN
    PERFORM public.transfer_student(
      'c1000003-0000-0000-0000-000000000003',
      'b1000002-0000-0000-0000-000000000002'
    );
  EXCEPTION WHEN insufficient_privilege THEN
    v_denied := true;
  END;

  IF NOT v_denied THEN
    RAISE EXCEPTION 'FAIL: inactive student was transferred';
  END IF;
END $$;

-- 2. رفض المشرف الثانوي إذا كان الفوج الجديد غير مسند إليه (رغم إشرافه على الفوج الأصلي)
SELECT set_config('request.jwt.claims', '{"sub":"a1000003-0000-0000-0000-000000000003","role":"authenticated"}', true);
DO $$
DECLARE
  v_denied BOOLEAN := false;
BEGIN
  BEGIN
    PERFORM public.transfer_student('c1000001-0000-0000-0000-000000000001', 'b1000003-0000-0000-0000-000000000003');
  EXCEPTION WHEN insufficient_privilege THEN
    v_denied := true;
  END;

  IF NOT v_denied THEN
    RAISE EXCEPTION 'FAIL: Secondary supervisor transferred to unassigned group';
  END IF;
END $$;

-- 2ب. رفض المشرف الثانوي إذا كان الفوج الأصلي غير مسند إليه (رغم إشرافه على الفوج المستهدف)
DO $$
DECLARE
  v_denied BOOLEAN := false;
BEGIN
  BEGIN
    PERFORM public.transfer_student('c1000002-0000-0000-0000-000000000002', 'b1000001-0000-0000-0000-000000000001');
  EXCEPTION WHEN insufficient_privilege THEN
    v_denied := true;
  END;

  IF NOT v_denied THEN
    RAISE EXCEPTION 'FAIL: Secondary supervisor transferred from unassigned group';
  END IF;
END $$;

-- التحقق من عدم تغيّر group_id وعدم إنشاء أي سجل في student_transfers بعد الرفض
SELECT set_config('request.jwt.claims', '{"sub":"a1000001-0000-0000-0000-000000000001","role":"authenticated"}', true);
DO $$
DECLARE
  v_g1 UUID;
  v_g2 UUID;
  v_tr_count INTEGER;
BEGIN
  SELECT group_id INTO v_g1 FROM public.students WHERE id = 'c1000001-0000-0000-0000-000000000001';
  SELECT group_id INTO v_g2 FROM public.students WHERE id = 'c1000002-0000-0000-0000-000000000002';
  SELECT count(*) INTO v_tr_count FROM public.student_transfers
  WHERE student_id IN (
    'c1000001-0000-0000-0000-000000000001',
    'c1000002-0000-0000-0000-000000000002',
    'c1000003-0000-0000-0000-000000000003'
  );

  IF v_g1 <> 'b1000001-0000-0000-0000-000000000001' OR v_g2 <> 'b1000003-0000-0000-0000-000000000003' THEN
    RAISE EXCEPTION 'FAIL: Student group_id changed despite rejected transfer';
  END IF;
  IF v_tr_count <> 0 THEN
    RAISE EXCEPTION 'FAIL: student_transfers row created despite rejected transfer';
  END IF;
END $$;

-- 2د. لا يسمح حتى للأدمن بتغيير group_id عبر UPDATE مباشر
DO $$
DECLARE
  v_denied BOOLEAN := false;
BEGIN
  BEGIN
    UPDATE public.students
    SET group_id = 'b1000002-0000-0000-0000-000000000002'
    WHERE id = 'c1000001-0000-0000-0000-000000000001';
  EXCEPTION WHEN insufficient_privilege THEN
    v_denied := true;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'FAIL: Admin changed students.group_id directly';
  END IF;
END $$;

SELECT set_config('request.jwt.claims', '{"sub":"a1000002-0000-0000-0000-000000000002","role":"authenticated"}', true);
DO $$
DECLARE
  v_denied BOOLEAN := false;
BEGIN
  BEGIN
    UPDATE public.students
    SET group_id = 'b1000002-0000-0000-0000-000000000002'
    WHERE id = 'c1000001-0000-0000-0000-000000000001';
  EXCEPTION WHEN insufficient_privilege THEN
    v_denied := true;
  END;
  IF NOT v_denied THEN
    RAISE EXCEPTION 'FAIL: Main supervisor changed students.group_id directly';
  END IF;
END $$;

-- إعادة التبديل للمشرف الثانوي لاختبار النقل المسموح
SELECT set_config('request.jwt.claims', '{"sub":"a1000003-0000-0000-0000-000000000003","role":"authenticated"}', true);

-- 3. نجاح المشرف الثانوي بين فوجين مسندين إليه
SELECT public.transfer_student('c1000001-0000-0000-0000-000000000001', 'b1000002-0000-0000-0000-000000000002', 'نقل مشرف ثانوي');

DO $$
DECLARE
  v_actor UUID;
  v_count INTEGER;
BEGIN
  SELECT count(*) INTO v_count
  FROM public.student_transfers
  WHERE student_id = 'c1000001-0000-0000-0000-000000000001'
    AND from_group_id = 'b1000001-0000-0000-0000-000000000001'
    AND to_group_id = 'b1000002-0000-0000-0000-000000000002'
    AND notes = 'نقل مشرف ثانوي';
  IF v_count <> 1 THEN
    RAISE EXCEPTION 'FAIL: expected one secondary transfer row, found %', v_count;
  END IF;

  SELECT transferred_by INTO v_actor
  FROM public.student_transfers
  WHERE student_id = 'c1000001-0000-0000-0000-000000000001'
    AND from_group_id = 'b1000001-0000-0000-0000-000000000001'
    AND to_group_id = 'b1000002-0000-0000-0000-000000000002'
    AND notes = 'نقل مشرف ثانوي';
  IF v_actor <> auth.uid() THEN
    RAISE EXCEPTION 'FAIL: secondary transferred_by does not match auth.uid()';
  END IF;
END $$;

-- 4. نجاح المشرف الرئيسي
SELECT set_config('request.jwt.claims', '{"sub":"a1000002-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT public.transfer_student('c1000001-0000-0000-0000-000000000001', 'b1000003-0000-0000-0000-000000000003', 'نقل مشرف رئيسي');

DO $$
DECLARE
  v_actor UUID;
BEGIN
  SELECT transferred_by INTO v_actor
  FROM public.student_transfers
  WHERE student_id = 'c1000001-0000-0000-0000-000000000001'
    AND from_group_id = 'b1000002-0000-0000-0000-000000000002'
    AND to_group_id = 'b1000003-0000-0000-0000-000000000003'
    AND notes = 'نقل مشرف رئيسي';
  IF v_actor <> auth.uid() THEN
    RAISE EXCEPTION 'FAIL: main supervisor transferred_by does not match auth.uid()';
  END IF;
END $$;

-- 5. نجاح الأدمن
SELECT set_config('request.jwt.claims', '{"sub":"a1000001-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.transfer_student('c1000001-0000-0000-0000-000000000001', 'b1000001-0000-0000-0000-000000000001', 'إرجاع أدمن');

DO $$
DECLARE
  v_actor UUID;
BEGIN
  SELECT transferred_by INTO v_actor
  FROM public.student_transfers
  WHERE student_id = 'c1000001-0000-0000-0000-000000000001'
    AND from_group_id = 'b1000003-0000-0000-0000-000000000003'
    AND to_group_id = 'b1000001-0000-0000-0000-000000000001'
    AND notes = 'إرجاع أدمن';
  IF v_actor <> auth.uid() THEN
    RAISE EXCEPTION 'FAIL: admin transferred_by does not match auth.uid()';
  END IF;
END $$;

ROLLBACK;
SELECT 'TRANSFER_STUDENT_TESTS_PASSED' AS result;
