-- Secure QR attendance: store only a SHA-256 token digest and perform the
-- student/session/scope checks in one database transaction.
ALTER TABLE public.students
  ADD COLUMN IF NOT EXISTS qr_token_hash text,
  ADD COLUMN IF NOT EXISTS qr_token_revoked_at timestamptz;

CREATE UNIQUE INDEX IF NOT EXISTS students_qr_token_hash_uq
  ON public.students (qr_token_hash)
  WHERE qr_token_hash IS NOT NULL;

CREATE OR REPLACE FUNCTION public.issue_student_qr_token(p_student_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_token text := encode(gen_random_bytes(32), 'hex');
  v_group_id uuid;
BEGIN
  SELECT group_id INTO v_group_id
  FROM public.students
  WHERE id = p_student_id AND deleted_at IS NULL AND is_active;
  IF v_group_id IS NULL OR NOT (
    public.current_user_role() IN ('admin'::public.user_role, 'main_supervisor'::public.user_role)
    OR public.can_access_group(v_group_id)
  ) THEN
    RAISE EXCEPTION 'qr issuance not authorized' USING ERRCODE = '42501';
  END IF;

  UPDATE public.students
  SET qr_token_hash = encode(digest(v_token, 'sha256'), 'hex'),
      qr_token_revoked_at = NULL,
      updated_at = now()
  WHERE id = p_student_id;
  RETURN v_token;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_qr_attendance(
  p_qr_token text,
  p_session_id uuid,
  p_recorded_at_device timestamptz DEFAULT now()
)
RETURNS TABLE(attendance_id uuid, created boolean, student_id uuid)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_student_id uuid;
  v_group_id uuid;
  v_created boolean;
  v_attendance_id uuid;
BEGIN
  IF p_qr_token IS NULL OR length(p_qr_token) <> 64 OR p_session_id IS NULL THEN
    RAISE EXCEPTION 'invalid QR attendance input' USING ERRCODE = '22023';
  END IF;
  SELECT st.id, st.group_id INTO v_student_id, v_group_id
  FROM public.students st
  WHERE st.qr_token_hash = encode(digest(p_qr_token, 'sha256'), 'hex')
    AND st.qr_token_revoked_at IS NULL AND st.deleted_at IS NULL AND st.is_active;
  IF v_student_id IS NULL THEN
    RAISE EXCEPTION 'invalid or revoked QR token' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sessions s
    WHERE s.id = p_session_id AND s.group_id = v_group_id
      AND COALESCE((s.allowed_ops->>'attendance')::boolean, false)
      AND public.is_session_open_now(s.id)
  ) OR NOT public.can_access_group(v_group_id) THEN
    RAISE EXCEPTION 'QR attendance is not authorized for this session' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.attendance(session_id, student_id, status, source, recorded_by, recorded_at_device)
  VALUES (p_session_id, v_student_id, 'present', 'qr', auth.uid(), p_recorded_at_device)
  ON CONFLICT (session_id, student_id) DO NOTHING
  RETURNING id INTO v_attendance_id;
  v_created := v_attendance_id IS NOT NULL;
  IF NOT v_created THEN
    SELECT a.id INTO v_attendance_id FROM public.attendance a
    WHERE a.session_id = p_session_id AND a.student_id = v_student_id;
  END IF;
  RETURN QUERY SELECT v_attendance_id, v_created, v_student_id;
END;
$$;

REVOKE ALL ON FUNCTION public.issue_student_qr_token(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.record_qr_attendance(text, uuid, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.issue_student_qr_token(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.record_qr_attendance(text, uuid, timestamptz) TO authenticated;
