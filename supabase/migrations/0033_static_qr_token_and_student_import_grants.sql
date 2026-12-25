-- 0033: static student QR token, pgcrypto resolution, student insert privileges.
BEGIN;

-- 1) Privileges needed by append_students_from_csv (SECURITY INVOKER).
--    RLS policy students_insert still decides which rows are allowed.
GRANT INSERT (first_name, last_name, birth_date, guardian_name,
              guardian_phone, group_id, is_active)
  ON public.students TO authenticated;
GRANT USAGE ON SEQUENCE public.student_code_seq TO authenticated;

-- 2) Token storage, outside the API-exposed schemas.
CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS private.student_qr_tokens (
  student_id uuid PRIMARY KEY REFERENCES public.students(id) ON DELETE CASCADE,
  token text NOT NULL CHECK (token ~ '^[0-9a-f]{64}$'),
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE private.student_qr_tokens ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.student_qr_tokens FROM PUBLIC, anon, authenticated;

-- 3) Return the same token on every call; rotate only after revocation.
CREATE OR REPLACE FUNCTION public.issue_student_qr_token(p_student_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_group_id uuid;
  v_hash text;
  v_revoked timestamptz;
  v_token text;
BEGIN
  SELECT s.group_id, s.qr_token_hash, s.qr_token_revoked_at
    INTO v_group_id, v_hash, v_revoked
  FROM public.students s
  WHERE s.id = p_student_id AND s.deleted_at IS NULL AND s.is_active
  FOR UPDATE;

  -- IS NOT TRUE: a NULL role (inactive or missing profile) must be refused.
  IF v_group_id IS NULL OR (
    public.current_user_role() IN ('admin'::public.user_role, 'main_supervisor'::public.user_role)
    OR public.can_access_group(v_group_id)
  ) IS NOT TRUE THEN
    RAISE EXCEPTION 'qr issuance not authorized' USING ERRCODE = '42501';
  END IF;

  SELECT t.token INTO v_token
  FROM private.student_qr_tokens t
  WHERE t.student_id = p_student_id;

  IF v_token IS NOT NULL AND v_revoked IS NULL
     AND v_hash = encode(extensions.digest(v_token, 'sha256'), 'hex') THEN
    RETURN v_token;
  END IF;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  INSERT INTO private.student_qr_tokens(student_id, token)
  VALUES (p_student_id, v_token)
  ON CONFLICT (student_id) DO UPDATE SET token = EXCLUDED.token, created_at = now();

  UPDATE public.students
  SET qr_token_hash = encode(extensions.digest(v_token, 'sha256'), 'hex'),
      qr_token_revoked_at = NULL,
      updated_at = now()
  WHERE id = p_student_id;
  RETURN v_token;
END;
$$;

REVOKE ALL ON FUNCTION public.issue_student_qr_token(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.issue_student_qr_token(uuid) TO authenticated;

-- 4) Scanning: resolve digest(), and fix the ambiguous "student_id"
--    (output column vs. ON CONFLICT column). Body otherwise as in 0019.
CREATE OR REPLACE FUNCTION public.record_qr_attendance(
  p_qr_token text,
  p_session_id uuid,
  p_recorded_at_device timestamptz DEFAULT now()
)
RETURNS TABLE(attendance_id uuid, created boolean, student_id uuid)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public, extensions
AS $$
#variable_conflict use_column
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

COMMIT;