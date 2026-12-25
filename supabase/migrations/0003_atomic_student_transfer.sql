-- ============================================================================
-- مدرسة روضة القرآن - Atomic Student Transfer RPC
-- 0003_atomic_student_transfer.sql
-- ============================================================================

BEGIN;

CREATE OR REPLACE FUNCTION public.transfer_student(
  p_student_id UUID,
  p_to_group_id UUID,
  p_notes TEXT DEFAULT NULL
)
RETURNS public.students
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor_id UUID;
  v_role public.user_role;
  v_student public.students%ROWTYPE;
  v_updated public.students%ROWTYPE;
BEGIN
  v_actor_id := auth.uid();
  v_role := public.current_user_role();

  IF v_actor_id IS NULL OR v_role IS NULL THEN
    RAISE EXCEPTION 'Unauthenticated or inactive user'
      USING ERRCODE = '42501';
  END IF;

  IF v_role NOT IN ('admin', 'main_supervisor', 'secondary_supervisor') THEN
    RAISE EXCEPTION 'Insufficient privileges to transfer student'
      USING ERRCODE = '42501';
  END IF;

  IF p_student_id IS NULL OR p_to_group_id IS NULL THEN
    RAISE EXCEPTION 'student_id and to_group_id are required'
      USING ERRCODE = '22023';
  END IF;

  -- قفل سجل الطالب أثناء النقل لمنع التعديلات المتزامنة
  SELECT * INTO v_student
  FROM public.students
  WHERE id = p_student_id AND deleted_at IS NULL
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Student not found or deleted'
      USING ERRCODE = 'P0002';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.groups g WHERE g.id = p_to_group_id) THEN
    RAISE EXCEPTION 'Target group not found'
      USING ERRCODE = 'P0002';
  END IF;

  IF v_student.group_id = p_to_group_id THEN
    RAISE EXCEPTION 'Student is already in the target group'
      USING ERRCODE = '22023';
  END IF;

  -- المشرف الثانوي مخوّل فقط إذا كان مسؤولاً عن الفوج القديم والجديد معاً
  IF v_role = 'secondary_supervisor' THEN
    IF NOT public.is_secondary_supervisor_of(v_student.group_id)
       OR NOT public.is_secondary_supervisor_of(p_to_group_id) THEN
      RAISE EXCEPTION 'Secondary supervisor must be assigned to both source and target groups'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  -- 1. تحديث فوج الطالب
  UPDATE public.students
  SET group_id = p_to_group_id
  WHERE id = p_student_id
  RETURNING * INTO v_updated;

  -- 2. توثيق عملية النقل
  INSERT INTO public.student_transfers (
    student_id,
    from_group_id,
    to_group_id,
    transferred_by,
    notes
  ) VALUES (
    p_student_id,
    v_student.group_id,
    p_to_group_id,
    v_actor_id,
    p_notes
  );

  -- 3. حفظ لقطة السجل التاريخي (لا يوجد trigger تلقائي على students)
  INSERT INTO public.student_history (
    student_id,
    snapshot,
    change_type,
    changed_by
  ) VALUES (
    p_student_id,
    pg_catalog.to_jsonb(v_student),
    'transfer',
    v_actor_id
  );

  RETURN v_updated;
END;
$$;

REVOKE ALL ON FUNCTION public.transfer_student(UUID, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.transfer_student(UUID, UUID, TEXT) TO authenticated;

COMMIT;
