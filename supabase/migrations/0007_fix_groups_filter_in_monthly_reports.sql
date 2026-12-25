-- ============================================================================
-- 0007: Fix groups filter in generate_auto_monthly_report (groups has no deleted_at)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.generate_auto_monthly_report()
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_algiers_now TIMESTAMP := (now() AT TIME ZONE 'Africa/Algiers');
  v_period_start DATE := date_trunc('month', v_algiers_now - interval '1 day')::date;
  v_period_end DATE := (date_trunc('month', v_algiers_now) - interval '1 day')::date;
  v_existing_id UUID;
  v_report_id UUID;
  v_total_students INTEGER;
  v_active_students INTEGER;
  v_att_rate DOUBLE PRECISION;
  v_avg_stars DOUBLE PRECISION;
  v_total_ayahs INTEGER;
  v_groups_json JSONB;
  v_students_json JSONB;
  v_summary JSONB;
BEGIN
  SELECT id INTO v_existing_id
  FROM public.reports
  WHERE report_type = 'monthly'
    AND is_auto = true
    AND period_start = v_period_start
    AND period_end = v_period_end
    AND group_id IS NULL
  LIMIT 1;

  IF v_existing_id IS NOT NULL THEN
    RETURN v_existing_id;
  END IF;

  SELECT
    COUNT(*),
    COUNT(*) FILTER (WHERE is_active)
  INTO v_total_students, v_active_students
  FROM public.students
  WHERE deleted_at IS NULL;

  SELECT
    CASE
      WHEN COUNT(*) > 0 THEN COUNT(*) FILTER (WHERE a.status = 'present')::double precision / COUNT(*)
      ELSE NULL
    END
  INTO v_att_rate
  FROM public.attendance a
  JOIN public.sessions s ON s.id = a.session_id
  WHERE s.session_date BETWEEN v_period_start AND v_period_end
    AND COALESCE((s.allowed_ops->>'attendance')::boolean, false) = true;

  SELECT AVG(r.stars)::double precision
  INTO v_avg_stars
  FROM public.student_ratings r
  JOIN public.sessions s ON s.id = r.session_id
  WHERE s.session_date BETWEEN v_period_start AND v_period_end;

  -- Unique memorized ayahs per student across surahs 2..114 (An-Nas to Al-Baqarah)
  SELECT COUNT(*)
  INTO v_total_ayahs
  FROM (
    SELECT DISTINCT m.student_id, m.surah_number, gs.ayah_num
    FROM public.memorization_records m
    JOIN public.sessions s ON s.id = m.session_id
    JOIN public.students st ON st.id = m.student_id
    CROSS JOIN LATERAL generate_series(m.ayah_from, m.ayah_to) AS gs(ayah_num)
    WHERE s.session_date BETWEEN v_period_start AND v_period_end
      AND m.surah_number BETWEEN 2 AND 114
      AND st.deleted_at IS NULL
  ) sub;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'group_id', g_stats.group_id,
        'group_name', g_stats.group_name,
        'total_students', g_stats.total_students,
        'active_students', g_stats.active_students,
        'attendance_rate', g_stats.attendance_rate,
        'average_stars', g_stats.average_stars,
        'total_memorized_ayahs', g_stats.total_memorized_ayahs
      )
      ORDER BY g_stats.total_memorized_ayahs DESC, g_stats.attendance_rate DESC NULLS LAST
    ),
    '[]'::jsonb
  )
  INTO v_groups_json
  FROM (
    SELECT
      g.id AS group_id,
      g.name AS group_name,
      (SELECT COUNT(*) FROM public.students st WHERE st.group_id = g.id AND st.deleted_at IS NULL) AS total_students,
      (SELECT COUNT(*) FROM public.students st WHERE st.group_id = g.id AND st.deleted_at IS NULL AND st.is_active) AS active_students,
      (
        SELECT COUNT(*) FILTER (WHERE a.status = 'present')::double precision / NULLIF(COUNT(*), 0)
        FROM public.attendance a
        JOIN public.sessions s ON s.id = a.session_id
        WHERE s.group_id = g.id
          AND s.session_date BETWEEN v_period_start AND v_period_end
          AND COALESCE((s.allowed_ops->>'attendance')::boolean, false) = true
      ) AS attendance_rate,
      (
        SELECT AVG(r.stars)::double precision
        FROM public.student_ratings r
        JOIN public.sessions s ON s.id = r.session_id
        WHERE s.group_id = g.id
          AND s.session_date BETWEEN v_period_start AND v_period_end
      ) AS average_stars,
      (
        SELECT COUNT(*)
        FROM (
          SELECT DISTINCT m.student_id, m.surah_number, gs.ayah_num
          FROM public.memorization_records m
          JOIN public.sessions s ON s.id = m.session_id
          JOIN public.students st ON st.id = m.student_id
          CROSS JOIN LATERAL generate_series(m.ayah_from, m.ayah_to) AS gs(ayah_num)
          WHERE s.group_id = g.id
            AND s.session_date BETWEEN v_period_start AND v_period_end
            AND m.surah_number BETWEEN 2 AND 114
            AND st.deleted_at IS NULL
        ) gm
      ) AS total_memorized_ayahs
    FROM public.groups g
  ) g_stats;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'student_id', st_stats.student_id,
        'student_name', st_stats.student_name,
        'group_id', st_stats.group_id,
        'memorized_ayahs', st_stats.memorized_ayahs,
        'attendance_rate', st_stats.attendance_rate,
        'average_stars', st_stats.average_stars
      )
      ORDER BY st_stats.memorized_ayahs DESC
    ),
    '[]'::jsonb
  )
  INTO v_students_json
  FROM (
    SELECT
      st.id AS student_id,
      trim(st.first_name || ' ' || st.last_name) AS student_name,
      st.group_id,
      (
        SELECT COUNT(*)
        FROM (
          SELECT DISTINCT m.surah_number, gs.ayah_num
          FROM public.memorization_records m
          JOIN public.sessions s ON s.id = m.session_id
          CROSS JOIN LATERAL generate_series(m.ayah_from, m.ayah_to) AS gs(ayah_num)
          WHERE m.student_id = st.id
            AND s.session_date BETWEEN v_period_start AND v_period_end
            AND m.surah_number BETWEEN 2 AND 114
        ) sm
      ) AS memorized_ayahs,
      (
        SELECT COUNT(*) FILTER (WHERE a.status = 'present')::double precision / NULLIF(COUNT(*), 0)
        FROM public.attendance a
        JOIN public.sessions s ON s.id = a.session_id
        WHERE a.student_id = st.id
          AND s.session_date BETWEEN v_period_start AND v_period_end
          AND COALESCE((s.allowed_ops->>'attendance')::boolean, false) = true
      ) AS attendance_rate,
      (
        SELECT AVG(r.stars)::double precision
        FROM public.student_ratings r
        JOIN public.sessions s ON s.id = r.session_id
        WHERE r.student_id = st.id
          AND s.session_date BETWEEN v_period_start AND v_period_end
      ) AS average_stars
    FROM public.students st
    WHERE st.deleted_at IS NULL
  ) st_stats;

  v_summary := jsonb_build_object(
    'total_students', COALESCE(v_total_students, 0),
    'active_students', COALESCE(v_active_students, 0),
    'overall_attendance_rate', v_att_rate,
    'overall_average_stars', v_avg_stars,
    'total_memorized_ayahs', COALESCE(v_total_ayahs, 0),
    'groups', v_groups_json,
    'students_by_progress', v_students_json
  );

  INSERT INTO public.reports (
    report_type,
    period_start,
    period_end,
    group_id,
    storage_path,
    summary_data,
    generated_by,
    is_auto
  ) VALUES (
    'monthly',
    v_period_start,
    v_period_end,
    NULL,
    NULL,
    v_summary,
    NULL,
    true
  )
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_report_id;

  IF v_report_id IS NULL THEN
    SELECT id INTO v_report_id
    FROM public.reports
    WHERE report_type = 'monthly'
      AND is_auto = true
      AND period_start = v_period_start
      AND period_end = v_period_end
      AND group_id IS NULL
    LIMIT 1;
  END IF;

  RETURN v_report_id;
END;
$$;
