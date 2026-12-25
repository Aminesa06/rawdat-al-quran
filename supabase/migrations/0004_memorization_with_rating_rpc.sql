-- ============================================================================
-- 0004: Atomic Memorization + Mandatory Rating RPC
-- ============================================================================

CREATE OR REPLACE FUNCTION save_memorization_with_rating(
  p_memorization_id UUID,
  p_rating_id UUID,
  p_session_id UUID,
  p_student_id UUID,
  p_surah_number INTEGER,
  p_ayah_from INTEGER,
  p_ayah_to INTEGER,
  p_page_number INTEGER,
  p_stars INTEGER,
  p_comment TEXT DEFAULT NULL,
  p_recorded_at_device TIMESTAMPTZ DEFAULT now(),
  p_is_late_entry BOOLEAN DEFAULT false
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_session sessions%ROWTYPE;
  v_student_group_id UUID;
  v_mem memorization_records%ROWTYPE;
  v_rat student_ratings%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Unauthenticated user' USING ERRCODE = '42501';
  END IF;

  IF p_stars IS NULL OR p_stars < 1 OR p_stars > 5 THEN
    RAISE EXCEPTION 'Rating stars must be between 1 and 5' USING ERRCODE = '23514';
  END IF;

  SELECT * INTO v_session
  FROM sessions
  WHERE id = p_session_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Session not found or not accessible' USING ERRCODE = '42501';
  END IF;

  IF COALESCE((v_session.allowed_ops->>'memorization')::BOOLEAN, false) IS NOT TRUE
     OR COALESCE((v_session.allowed_ops->>'rating')::BOOLEAN, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'Memorization and rating must both be enabled for this session'
      USING ERRCODE = '42501';
  END IF;

  SELECT group_id INTO v_student_group_id
  FROM students
  WHERE id = p_student_id
    AND deleted_at IS NULL;

  IF v_student_group_id IS NULL OR v_student_group_id <> v_session.group_id THEN
    RAISE EXCEPTION 'Student does not belong to the session group'
      USING ERRCODE = '42501';
  END IF;

  INSERT INTO memorization_records (
    id,
    session_id,
    student_id,
    surah_number,
    ayah_from,
    ayah_to,
    page_number,
    recorded_by,
    recorded_at_device,
    is_late_entry
  ) VALUES (
    p_memorization_id,
    p_session_id,
    p_student_id,
    p_surah_number,
    p_ayah_from,
    p_ayah_to,
    p_page_number,
    v_uid,
    p_recorded_at_device,
    p_is_late_entry
  )
  RETURNING * INTO v_mem;

  INSERT INTO student_ratings (
    id,
    session_id,
    student_id,
    stars,
    comment,
    rated_by,
    recorded_at_device,
    is_late_entry
  ) VALUES (
    p_rating_id,
    p_session_id,
    p_student_id,
    p_stars,
    p_comment,
    v_uid,
    p_recorded_at_device,
    p_is_late_entry
  )
  ON CONFLICT (session_id, student_id) DO UPDATE
  SET
    stars = EXCLUDED.stars,
    comment = EXCLUDED.comment,
    is_late_entry = EXCLUDED.is_late_entry
  RETURNING * INTO v_rat;

  RETURN jsonb_build_object(
    'memorization', to_jsonb(v_mem),
    'rating', to_jsonb(v_rat)
  );
END;
$$;

REVOKE ALL ON FUNCTION save_memorization_with_rating(
  UUID, UUID, UUID, UUID, INTEGER, INTEGER, INTEGER, INTEGER, INTEGER, TEXT, TIMESTAMPTZ, BOOLEAN
) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION save_memorization_with_rating(
  UUID, UUID, UUID, UUID, INTEGER, INTEGER, INTEGER, INTEGER, INTEGER, TEXT, TIMESTAMPTZ, BOOLEAN
) TO authenticated;

GRANT SELECT ON public.sessions TO authenticated;
GRANT SELECT ON public.students TO authenticated;
GRANT SELECT, INSERT ON public.memorization_records TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.student_ratings TO authenticated;
