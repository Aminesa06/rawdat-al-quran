-- Allow an active secondary supervisor to record memorization for assigned
-- groups before, during, and after the session. The existing group scope and
-- session feature flags remain enforced.
BEGIN;

CREATE OR REPLACE FUNCTION public.save_memorization_with_rating(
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
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_role user_role;
  v_group_id UUID;
  v_session_date DATE;
  v_start TIME;
  v_end TIME;
  v_allowed JSONB;
  v_student_group_id UUID;
  v_student_active BOOLEAN;
  v_student_deleted_at TIMESTAMPTZ;
  v_mem public.memorization_records%ROWTYPE;
  v_rating public.student_ratings%ROWTYPE;
  v_has_mem BOOLEAN;
  v_has_rating BOOLEAN;
  v_now_local TIMESTAMP := now() AT TIME ZONE 'Africa/Algiers';
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication is required' USING ERRCODE = '42501';
  END IF;

  SELECT role INTO v_role
  FROM public.profiles
  WHERE id = v_uid AND is_active = true;
  IF v_role IS NULL THEN
    RAISE EXCEPTION 'An active authenticated profile is required'
      USING ERRCODE = '42501';
  END IF;

  IF p_stars < 1 OR p_stars > 5
     OR p_surah_number < 1 OR p_surah_number > 114
     OR p_ayah_from < 1 OR p_ayah_to < p_ayah_from
     OR p_page_number < 1 OR p_page_number > 604 THEN
    RAISE EXCEPTION 'Invalid memorization or rating data' USING ERRCODE = '23514';
  END IF;

  SELECT s.group_id, s.session_date, s.start_time, s.end_time, s.allowed_ops
  INTO v_group_id, v_session_date, v_start, v_end, v_allowed
  FROM public.sessions s
  WHERE s.id = p_session_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Session was not found' USING ERRCODE = '23503';
  END IF;

  IF COALESCE((v_allowed ->> 'memorization')::BOOLEAN, false) IS NOT TRUE
     OR COALESCE((v_allowed ->> 'rating')::BOOLEAN, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'Memorization and rating are disabled for this session'
      USING ERRCODE = '42501';
  END IF;

  SELECT st.group_id, st.is_active, st.deleted_at
  INTO v_student_group_id, v_student_active, v_student_deleted_at
  FROM public.students st
  WHERE st.id = p_student_id
  FOR UPDATE;
  IF NOT FOUND
     OR v_student_group_id IS DISTINCT FROM v_group_id
     OR v_student_deleted_at IS NOT NULL
     OR v_student_active IS NOT TRUE THEN
    RAISE EXCEPTION 'Student is not valid for this session' USING ERRCODE = '42501';
  END IF;

  IF NOT (
    v_role IN ('admin'::user_role, 'main_supervisor'::user_role)
    OR (v_role = 'instructor'::user_role
        AND public.is_instructor_of(v_group_id)
        AND v_session_date = v_now_local::DATE
        AND v_now_local::TIME >= v_start
        AND v_now_local::TIME < v_end)
    OR (v_role = 'secondary_supervisor'::user_role
        AND public.is_secondary_supervisor_of(v_group_id))
  ) THEN
    RAISE EXCEPTION 'The user is outside the session scope'
      USING ERRCODE = '42501';
  END IF;

  SELECT EXISTS(
    SELECT 1 FROM public.memorization_records WHERE id = p_memorization_id
  ) INTO v_has_mem;

  -- An update is valid only when the paired rating already exists. A missing
  -- rating must never be silently created as a default during an update.
  IF v_has_mem THEN
    SELECT EXISTS (
      SELECT 1 FROM public.student_ratings
      WHERE session_id = p_session_id AND student_id = p_student_id
    ) INTO v_has_rating;
    IF NOT v_has_rating THEN
      RAISE EXCEPTION 'Memorization update requires an existing paired rating'
        USING ERRCODE = '42501';
    END IF;
    PERFORM 1 FROM public.student_ratings
    WHERE session_id = p_session_id AND student_id = p_student_id
    FOR UPDATE;
  END IF;

  IF v_has_mem THEN
    UPDATE public.memorization_records
    SET session_id = p_session_id,
        student_id = p_student_id,
        surah_number = p_surah_number,
        ayah_from = p_ayah_from,
        ayah_to = p_ayah_to,
        page_number = p_page_number,
        is_late_entry = p_is_late_entry,
        recorded_at_device = p_recorded_at_device
    WHERE id = p_memorization_id
      AND session_id = p_session_id
      AND student_id = p_student_id
    RETURNING * INTO v_mem;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Memorization record scope mismatch' USING ERRCODE = '42501';
    END IF;
  ELSE
    INSERT INTO public.memorization_records(
      id, session_id, student_id, surah_number, ayah_from, ayah_to,
      page_number, recorded_by, recorded_at_device, is_late_entry
    ) VALUES (
      p_memorization_id, p_session_id, p_student_id, p_surah_number,
      p_ayah_from, p_ayah_to, p_page_number, v_uid,
      p_recorded_at_device, p_is_late_entry
    ) RETURNING * INTO v_mem;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.student_ratings r
    WHERE r.id = p_rating_id
      AND (r.session_id IS DISTINCT FROM p_session_id
           OR r.student_id IS DISTINCT FROM p_student_id)
  ) THEN
    RAISE EXCEPTION 'Rating record scope mismatch' USING ERRCODE = '42501';
  END IF;

  IF v_has_mem THEN
    UPDATE public.student_ratings
    SET stars = p_stars,
        comment = p_comment,
        rated_by = v_uid,
        recorded_at_device = p_recorded_at_device,
        is_late_entry = p_is_late_entry
    WHERE session_id = p_session_id AND student_id = p_student_id
    RETURNING * INTO v_rating;
  ELSE
    INSERT INTO public.student_ratings(
      id, session_id, student_id, stars, comment, rated_by,
      recorded_at_device, is_late_entry
    ) VALUES (
      p_rating_id, p_session_id, p_student_id, p_stars, p_comment, v_uid,
      p_recorded_at_device, p_is_late_entry
    )
    ON CONFLICT (session_id, student_id) DO UPDATE
    SET stars = EXCLUDED.stars,
        comment = EXCLUDED.comment,
        rated_by = v_uid,
        recorded_at_device = EXCLUDED.recorded_at_device,
        is_late_entry = EXCLUDED.is_late_entry
    RETURNING * INTO v_rating;
  END IF;

  RETURN jsonb_build_object(
    'memorization', to_jsonb(v_mem),
    'rating', to_jsonb(v_rating)
  );
END;
$$;

COMMIT;
