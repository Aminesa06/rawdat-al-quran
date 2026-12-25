-- ============================================================================
-- مدرسة روضة القرآن - Row Level Security (RLS) Policies
-- Strict role-based & group-scoped access control (Transactional & Idempotent)
-- ============================================================================

BEGIN;

-- ----------------------------------------------------------------------------
-- Helper Functions (SECURITY DEFINER with fixed search_path = public)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION current_user_role()
RETURNS user_role
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT role FROM profiles
  WHERE id = auth.uid() AND is_active = true
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION is_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT current_user_role() = 'admin';
$$;

CREATE OR REPLACE FUNCTION is_admin_or_main()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT current_user_role() IN ('admin', 'main_supervisor');
$$;

CREATE OR REPLACE FUNCTION is_secondary_supervisor_of(p_group_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM groups g
    JOIN profiles p ON p.id = auth.uid()
    WHERE g.id = p_group_id
      AND g.secondary_supervisor_id = auth.uid()
      AND p.role = 'secondary_supervisor'
      AND p.is_active = true
  );
$$;

CREATE OR REPLACE FUNCTION is_instructor_of(p_group_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM group_instructors gi
    JOIN profiles p ON p.id = auth.uid()
    WHERE gi.group_id = p_group_id
      AND gi.instructor_id = auth.uid()
      AND p.role = 'instructor'
      AND p.is_active = true
  );
$$;

CREATE OR REPLACE FUNCTION can_access_group(p_group_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT is_admin_or_main()
    OR is_secondary_supervisor_of(p_group_id)
    OR is_instructor_of(p_group_id);
$$;

CREATE OR REPLACE FUNCTION is_session_open_now(p_session_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM sessions s
    WHERE s.id = p_session_id
      AND (now() AT TIME ZONE 'Africa/Algiers')
          BETWEEN (s.session_date + s.start_time) AND (s.session_date + s.end_time)
  );
$$;

CREATE OR REPLACE FUNCTION is_session_ended_now(p_session_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM sessions s
    WHERE s.id = p_session_id
      AND (now() AT TIME ZONE 'Africa/Algiers') > (s.session_date + s.end_time)
  );
$$;

-- Drop old signature if it exists so only (UUID, TEXT) remains
DROP FUNCTION IF EXISTS search_assignable_instructors(TEXT);

-- Safe RPC for searching active instructors to assign to a specific group (minimal fields only)
CREATE OR REPLACE FUNCTION search_assignable_instructors(
  p_group_id UUID,
  p_query TEXT DEFAULT ''
)
RETURNS TABLE (
  id UUID,
  full_name TEXT,
  username TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role public.user_role;
  v_clean_query TEXT;
BEGIN
  v_role := public.current_user_role();
  IF v_role IS NULL OR v_role NOT IN ('admin', 'main_supervisor', 'secondary_supervisor') THEN
    RAISE EXCEPTION 'Insufficient privileges to search assignable instructors'
      USING ERRCODE = '42501';
  END IF;

  IF p_group_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.groups g WHERE g.id = p_group_id) THEN
    RAISE EXCEPTION 'Invalid or non-existent group_id'
      USING ERRCODE = '22023';
  END IF;

  IF v_role = 'secondary_supervisor' AND NOT public.is_secondary_supervisor_of(p_group_id) THEN
    RAISE EXCEPTION 'Not authorized for this group'
      USING ERRCODE = '42501';
  END IF;

  v_clean_query := pg_catalog.coalesce(pg_catalog.btrim(p_query), '');

  RETURN QUERY
  SELECT p.id, p.full_name, p.username
  FROM public.profiles p
  WHERE p.role = 'instructor'
    AND p.is_active = true
    AND NOT EXISTS (
      SELECT 1 FROM public.group_instructors gi
      WHERE gi.group_id = p_group_id AND gi.instructor_id = p.id
    )
    AND (
      v_clean_query = ''
      OR p.full_name ILIKE '%' || v_clean_query || '%'
      OR p.username ILIKE '%' || v_clean_query || '%'
    )
  ORDER BY p.full_name
  LIMIT 50;
END;
$$;

-- Restrict EXECUTE on SECURITY DEFINER functions to authenticated users only
REVOKE ALL ON FUNCTION current_user_role() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION current_user_role() TO authenticated;

REVOKE ALL ON FUNCTION is_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION is_admin() TO authenticated;

REVOKE ALL ON FUNCTION is_admin_or_main() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION is_admin_or_main() TO authenticated;

REVOKE ALL ON FUNCTION is_secondary_supervisor_of(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION is_secondary_supervisor_of(UUID) TO authenticated;

REVOKE ALL ON FUNCTION is_instructor_of(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION is_instructor_of(UUID) TO authenticated;

REVOKE ALL ON FUNCTION can_access_group(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION can_access_group(UUID) TO authenticated;

REVOKE ALL ON FUNCTION is_session_open_now(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION is_session_open_now(UUID) TO authenticated;

REVOKE ALL ON FUNCTION is_session_ended_now(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION is_session_ended_now(UUID) TO authenticated;

REVOKE ALL ON FUNCTION search_assignable_instructors(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION search_assignable_instructors(UUID, TEXT) TO authenticated;

-- ----------------------------------------------------------------------------
-- Creator Column Immutability Triggers (protects recorded_by / rated_by on UPDATE)
-- Allows supervisors/admins to edit records after session ends without forging creator.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION prevent_recorded_by_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.recorded_by IS DISTINCT FROM OLD.recorded_by THEN
    RAISE EXCEPTION 'Cannot modify recorded_by after creation'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION prevent_rated_by_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.rated_by IS DISTINCT FROM OLD.rated_by THEN
    RAISE EXCEPTION 'Cannot modify rated_by after creation'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_attendance_protect_creator ON attendance;
CREATE TRIGGER trg_attendance_protect_creator
  BEFORE UPDATE ON attendance
  FOR EACH ROW EXECUTE FUNCTION prevent_recorded_by_change();

DROP TRIGGER IF EXISTS trg_memorization_protect_creator ON memorization_records;
CREATE TRIGGER trg_memorization_protect_creator
  BEFORE UPDATE ON memorization_records
  FOR EACH ROW EXECUTE FUNCTION prevent_recorded_by_change();

DROP TRIGGER IF EXISTS trg_ratings_protect_creator ON student_ratings;
CREATE TRIGGER trg_ratings_protect_creator
  BEFORE UPDATE ON student_ratings
  FOR EACH ROW EXECUTE FUNCTION prevent_rated_by_change();

-- ----------------------------------------------------------------------------
-- Enable RLS on all 24 tables
-- ----------------------------------------------------------------------------
ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE user_devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE group_instructors ENABLE ROW LEVEL SECURITY;
ALTER TABLE students ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_transfers ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE weekly_schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE attendance ENABLE ROW LEVEL SECURITY;
ALTER TABLE memorization_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_ratings ENABLE ROW LEVEL SECURITY;
ALTER TABLE student_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE announcements ENABLE ROW LEVEL SECURITY;
ALTER TABLE documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE school_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE activity_attendance ENABLE ROW LEVEL SECURITY;
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE activity_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE sync_conflicts ENABLE ROW LEVEL SECURITY;
ALTER TABLE backups ENABLE ROW LEVEL SECURITY;
ALTER TABLE app_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE app_usage_weekly ENABLE ROW LEVEL SECURITY;

-- ----------------------------------------------------------------------------
-- Profiles & Devices
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS profiles_select ON profiles;
CREATE POLICY profiles_select ON profiles FOR SELECT
  USING (
    id = auth.uid()
    OR is_admin_or_main()
    OR (
      current_user_role() = 'secondary_supervisor'
      AND role = 'instructor'
      AND EXISTS (
        SELECT 1 FROM group_instructors gi
        WHERE gi.instructor_id = profiles.id
          AND is_secondary_supervisor_of(gi.group_id)
      )
    )
  );

DROP POLICY IF EXISTS profiles_insert ON profiles;
CREATE POLICY profiles_insert ON profiles FOR INSERT
  WITH CHECK (
    is_admin()
    OR (current_user_role() = 'main_supervisor' AND role IN ('secondary_supervisor', 'instructor'))
  );

DROP POLICY IF EXISTS profiles_update ON profiles;
CREATE POLICY profiles_update ON profiles FOR UPDATE
  USING (
    is_admin()
    OR (current_user_role() = 'main_supervisor' AND role IN ('secondary_supervisor', 'instructor'))
  )
  WITH CHECK (
    is_admin()
    OR (current_user_role() = 'main_supervisor' AND role IN ('secondary_supervisor', 'instructor'))
  );

DROP POLICY IF EXISTS user_devices_own ON user_devices;
CREATE POLICY user_devices_own ON user_devices FOR ALL
  USING (user_id = auth.uid() OR is_admin_or_main())
  WITH CHECK (user_id = auth.uid() OR is_admin_or_main());

-- ----------------------------------------------------------------------------
-- Groups & Group Instructors
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS groups_select ON groups;
CREATE POLICY groups_select ON groups FOR SELECT
  USING (can_access_group(id));

DROP POLICY IF EXISTS groups_manage ON groups;
CREATE POLICY groups_manage ON groups FOR ALL
  USING (is_admin_or_main())
  WITH CHECK (is_admin_or_main());

DROP POLICY IF EXISTS group_instructors_select ON group_instructors;
CREATE POLICY group_instructors_select ON group_instructors FOR SELECT
  USING (can_access_group(group_id));

DROP POLICY IF EXISTS group_instructors_manage ON group_instructors;
CREATE POLICY group_instructors_manage ON group_instructors FOR INSERT
  WITH CHECK (is_admin_or_main() OR is_secondary_supervisor_of(group_id));

DROP POLICY IF EXISTS group_instructors_update ON group_instructors;
CREATE POLICY group_instructors_update ON group_instructors FOR UPDATE
  USING (is_admin_or_main() OR is_secondary_supervisor_of(group_id))
  WITH CHECK (is_admin_or_main() OR is_secondary_supervisor_of(group_id));

DROP POLICY IF EXISTS group_instructors_delete ON group_instructors;
CREATE POLICY group_instructors_delete ON group_instructors FOR DELETE
  USING (is_admin_or_main() OR is_secondary_supervisor_of(group_id));

-- ----------------------------------------------------------------------------
-- Students, Transfers & History
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS students_select ON students;
CREATE POLICY students_select ON students FOR SELECT
  USING (deleted_at IS NULL AND can_access_group(group_id));

DROP POLICY IF EXISTS students_insert ON students;
CREATE POLICY students_insert ON students FOR INSERT
  WITH CHECK (is_admin_or_main() OR is_secondary_supervisor_of(group_id));

DROP POLICY IF EXISTS students_update ON students;
CREATE POLICY students_update ON students FOR UPDATE
  USING (is_admin_or_main() OR is_secondary_supervisor_of(group_id))
  WITH CHECK (is_admin_or_main() OR is_secondary_supervisor_of(group_id));

DROP POLICY IF EXISTS students_delete_admin_only ON students;
CREATE POLICY students_delete_admin_only ON students FOR DELETE
  USING (is_admin());

DROP POLICY IF EXISTS student_transfers_select ON student_transfers;
CREATE POLICY student_transfers_select ON student_transfers FOR SELECT
  USING (
    is_admin_or_main()
    OR is_secondary_supervisor_of(to_group_id)
    OR is_secondary_supervisor_of(from_group_id)
  );

DROP POLICY IF EXISTS student_transfers_insert ON student_transfers;
CREATE POLICY student_transfers_insert ON student_transfers FOR INSERT
  WITH CHECK (is_admin_or_main());

DROP POLICY IF EXISTS student_history_select ON student_history;
CREATE POLICY student_history_select ON student_history FOR SELECT
  USING (is_admin_or_main());

DROP POLICY IF EXISTS student_history_insert ON student_history;
CREATE POLICY student_history_insert ON student_history FOR INSERT
  WITH CHECK (
    changed_by = auth.uid()
    AND (
      is_admin_or_main()
      OR EXISTS (
        SELECT 1 FROM students st
        WHERE st.id = student_history.student_id
          AND is_secondary_supervisor_of(st.group_id)
      )
    )
  );

-- ----------------------------------------------------------------------------
-- Weekly Schedules & Sessions
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS schedules_select ON weekly_schedules;
CREATE POLICY schedules_select ON weekly_schedules FOR SELECT
  USING (can_access_group(group_id));

DROP POLICY IF EXISTS schedules_manage ON weekly_schedules;
CREATE POLICY schedules_manage ON weekly_schedules FOR ALL
  USING (is_admin_or_main() OR is_secondary_supervisor_of(group_id))
  WITH CHECK (is_admin_or_main() OR is_secondary_supervisor_of(group_id));

DROP POLICY IF EXISTS sessions_select ON sessions;
CREATE POLICY sessions_select ON sessions FOR SELECT
  USING (can_access_group(group_id));

DROP POLICY IF EXISTS sessions_manage ON sessions;
CREATE POLICY sessions_manage ON sessions FOR ALL
  USING (is_admin_or_main() OR is_secondary_supervisor_of(group_id))
  WITH CHECK (is_admin_or_main() OR is_secondary_supervisor_of(group_id));

-- ----------------------------------------------------------------------------
-- Attendance (Group match enforced + recorded_by protected)
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS attendance_select ON attendance;
CREATE POLICY attendance_select ON attendance FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM sessions s WHERE s.id = attendance.session_id AND can_access_group(s.group_id)
    )
  );

DROP POLICY IF EXISTS attendance_insert ON attendance;
CREATE POLICY attendance_insert ON attendance FOR INSERT
  WITH CHECK (
    recorded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM sessions s
      JOIN students st ON st.id = attendance.student_id AND st.group_id = s.group_id
      WHERE s.id = attendance.session_id
        AND (
          is_admin_or_main()
          OR (is_instructor_of(s.group_id) AND is_session_open_now(s.id))
          OR (is_secondary_supervisor_of(s.group_id) AND is_session_ended_now(s.id))
        )
    )
  );

DROP POLICY IF EXISTS attendance_update ON attendance;
CREATE POLICY attendance_update ON attendance FOR UPDATE
  USING (
    is_admin_or_main()
    OR EXISTS (
      SELECT 1 FROM sessions s WHERE s.id = attendance.session_id AND (
        (is_instructor_of(s.group_id) AND is_session_open_now(s.id))
        OR (is_secondary_supervisor_of(s.group_id) AND is_session_ended_now(s.id))
      )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM sessions s
      JOIN students st ON st.id = attendance.student_id AND st.group_id = s.group_id
      WHERE s.id = attendance.session_id
        AND (
          is_admin_or_main()
          OR (is_instructor_of(s.group_id) AND is_session_open_now(s.id))
          OR (is_secondary_supervisor_of(s.group_id) AND is_session_ended_now(s.id))
        )
    )
  );

DROP POLICY IF EXISTS attendance_delete_admin_only ON attendance;
CREATE POLICY attendance_delete_admin_only ON attendance FOR DELETE
  USING (is_admin());

-- ----------------------------------------------------------------------------
-- Memorization Records (Group match enforced + recorded_by protected)
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS memorization_select ON memorization_records;
CREATE POLICY memorization_select ON memorization_records FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM sessions s WHERE s.id = memorization_records.session_id AND can_access_group(s.group_id)
    )
  );

DROP POLICY IF EXISTS memorization_insert ON memorization_records;
CREATE POLICY memorization_insert ON memorization_records FOR INSERT
  WITH CHECK (
    recorded_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM sessions s
      JOIN students st ON st.id = memorization_records.student_id AND st.group_id = s.group_id
      WHERE s.id = memorization_records.session_id
        AND (
          is_admin_or_main()
          OR (is_instructor_of(s.group_id) AND is_session_open_now(s.id))
          OR (is_secondary_supervisor_of(s.group_id) AND is_session_ended_now(s.id))
        )
    )
  );

DROP POLICY IF EXISTS memorization_update ON memorization_records;
CREATE POLICY memorization_update ON memorization_records FOR UPDATE
  USING (
    is_admin_or_main()
    OR EXISTS (
      SELECT 1 FROM sessions s WHERE s.id = memorization_records.session_id AND (
        (is_instructor_of(s.group_id) AND is_session_open_now(s.id))
        OR (is_secondary_supervisor_of(s.group_id) AND is_session_ended_now(s.id))
      )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM sessions s
      JOIN students st ON st.id = memorization_records.student_id AND st.group_id = s.group_id
      WHERE s.id = memorization_records.session_id
        AND (
          is_admin_or_main()
          OR (is_instructor_of(s.group_id) AND is_session_open_now(s.id))
          OR (is_secondary_supervisor_of(s.group_id) AND is_session_ended_now(s.id))
        )
    )
  );

DROP POLICY IF EXISTS memorization_delete_admin_only ON memorization_records;
CREATE POLICY memorization_delete_admin_only ON memorization_records FOR DELETE
  USING (is_admin());

-- ----------------------------------------------------------------------------
-- Student Ratings (Group match enforced + rated_by protected)
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS ratings_select ON student_ratings;
CREATE POLICY ratings_select ON student_ratings FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM sessions s WHERE s.id = student_ratings.session_id AND can_access_group(s.group_id)
    )
  );

DROP POLICY IF EXISTS ratings_insert ON student_ratings;
CREATE POLICY ratings_insert ON student_ratings FOR INSERT
  WITH CHECK (
    rated_by = auth.uid()
    AND EXISTS (
      SELECT 1 FROM sessions s
      JOIN students st ON st.id = student_ratings.student_id AND st.group_id = s.group_id
      WHERE s.id = student_ratings.session_id
        AND (
          is_admin_or_main()
          OR (is_instructor_of(s.group_id) AND is_session_open_now(s.id))
          OR (is_secondary_supervisor_of(s.group_id) AND is_session_ended_now(s.id))
        )
    )
  );

DROP POLICY IF EXISTS ratings_update ON student_ratings;
CREATE POLICY ratings_update ON student_ratings FOR UPDATE
  USING (
    is_admin_or_main()
    OR EXISTS (
      SELECT 1 FROM sessions s WHERE s.id = student_ratings.session_id AND (
        (is_instructor_of(s.group_id) AND is_session_open_now(s.id))
        OR (is_secondary_supervisor_of(s.group_id) AND is_session_ended_now(s.id))
      )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM sessions s
      JOIN students st ON st.id = student_ratings.student_id AND st.group_id = s.group_id
      WHERE s.id = student_ratings.session_id
        AND (
          is_admin_or_main()
          OR (is_instructor_of(s.group_id) AND is_session_open_now(s.id))
          OR (is_secondary_supervisor_of(s.group_id) AND is_session_ended_now(s.id))
        )
    )
  );

DROP POLICY IF EXISTS ratings_delete_admin_only ON student_ratings;
CREATE POLICY ratings_delete_admin_only ON student_ratings FOR DELETE
  USING (is_admin());

-- ----------------------------------------------------------------------------
-- Student Notes (Instructor edits OWN notes only)
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS notes_select ON student_notes;
CREATE POLICY notes_select ON student_notes FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM students st WHERE st.id = student_notes.student_id AND can_access_group(st.group_id)
    )
  );

DROP POLICY IF EXISTS notes_insert ON student_notes;
CREATE POLICY notes_insert ON student_notes FOR INSERT
  WITH CHECK (
    author_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM students st WHERE st.id = student_notes.student_id AND can_access_group(st.group_id)
    )
  );

DROP POLICY IF EXISTS notes_update ON student_notes;
CREATE POLICY notes_update ON student_notes FOR UPDATE
  USING (
    is_admin_or_main()
    OR author_id = auth.uid()
  )
  WITH CHECK (
    (is_admin_or_main() OR author_id = auth.uid())
    AND EXISTS (
      SELECT 1 FROM students st WHERE st.id = student_notes.student_id AND can_access_group(st.group_id)
    )
  );

DROP POLICY IF EXISTS notes_delete_admin_only ON student_notes;
CREATE POLICY notes_delete_admin_only ON student_notes FOR DELETE
  USING (is_admin());

-- ----------------------------------------------------------------------------
-- Announcements, Documents, Activities, Notifications, Reports
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS announcements_select ON announcements;
CREATE POLICY announcements_select ON announcements FOR SELECT
  USING (
    is_admin_or_main()
    OR target_scope = 'all'
    OR (target_scope = 'users' AND auth.uid() = ANY(target_ids))
    OR (target_scope = 'groups' AND EXISTS (
      SELECT 1 FROM unnest(target_ids) AS gid WHERE can_access_group(gid)
    ))
  );

DROP POLICY IF EXISTS announcements_manage ON announcements;
CREATE POLICY announcements_manage ON announcements FOR ALL
  USING (
    is_admin_or_main()
    OR (current_user_role() = 'secondary_supervisor' AND created_by = auth.uid())
  )
  WITH CHECK (
    is_admin_or_main()
    OR (
      current_user_role() = 'secondary_supervisor'
      AND created_by = auth.uid()
      AND target_scope <> 'all'
      AND cardinality(target_ids) > 0
      AND (
        (target_scope = 'groups' AND NOT EXISTS (
          SELECT 1 FROM unnest(target_ids) AS gid WHERE NOT is_secondary_supervisor_of(gid)
        ))
        OR (target_scope = 'users' AND NOT EXISTS (
          SELECT 1 FROM unnest(target_ids) AS uid
          WHERE NOT EXISTS (
            SELECT 1 FROM group_instructors gi
            WHERE gi.instructor_id = uid AND is_secondary_supervisor_of(gi.group_id)
          )
        ))
      )
    )
  );

DROP POLICY IF EXISTS documents_select ON documents;
CREATE POLICY documents_select ON documents FOR SELECT
  USING (
    is_admin_or_main()
    OR target_scope = 'all'
    OR (target_scope = 'users' AND auth.uid() = ANY(target_ids))
    OR (target_scope = 'groups' AND EXISTS (
      SELECT 1 FROM unnest(target_ids) AS gid WHERE can_access_group(gid)
    ))
  );

DROP POLICY IF EXISTS documents_manage ON documents;
CREATE POLICY documents_manage ON documents FOR ALL
  USING (is_admin_or_main())
  WITH CHECK (is_admin_or_main());

DROP POLICY IF EXISTS activities_select ON school_activities;
CREATE POLICY activities_select ON school_activities FOR SELECT
  USING (
    is_admin_or_main()
    OR cardinality(target_group_ids) = 0
    OR EXISTS (
      SELECT 1 FROM unnest(target_group_ids) AS gid WHERE can_access_group(gid)
    )
  );

DROP POLICY IF EXISTS activities_manage ON school_activities;
CREATE POLICY activities_manage ON school_activities FOR ALL
  USING (
    is_admin_or_main()
    OR (current_user_role() = 'secondary_supervisor' AND created_by = auth.uid())
  )
  WITH CHECK (
    is_admin_or_main()
    OR (
      current_user_role() = 'secondary_supervisor'
      AND created_by = auth.uid()
      AND cardinality(target_group_ids) > 0
      AND NOT EXISTS (
        SELECT 1 FROM unnest(target_group_ids) AS gid WHERE NOT is_secondary_supervisor_of(gid)
      )
    )
  );

DROP POLICY IF EXISTS activity_attendance_select ON activity_attendance;
CREATE POLICY activity_attendance_select ON activity_attendance FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM students st WHERE st.id = activity_attendance.student_id AND can_access_group(st.group_id)
    )
  );

DROP POLICY IF EXISTS activity_attendance_manage ON activity_attendance;
CREATE POLICY activity_attendance_manage ON activity_attendance FOR ALL
  USING (
    EXISTS (
      SELECT 1 FROM students st WHERE st.id = activity_attendance.student_id AND can_access_group(st.group_id)
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM students st WHERE st.id = activity_attendance.student_id AND can_access_group(st.group_id)
    )
  );

DROP POLICY IF EXISTS notifications_own ON notifications;
CREATE POLICY notifications_own ON notifications FOR ALL
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS reports_select ON reports;
CREATE POLICY reports_select ON reports FOR SELECT
  USING (
    is_admin_or_main()
    OR (group_id IS NOT NULL AND is_secondary_supervisor_of(group_id))
  );

DROP POLICY IF EXISTS reports_manage ON reports;
CREATE POLICY reports_manage ON reports FOR INSERT
  WITH CHECK (is_admin());

-- ----------------------------------------------------------------------------
-- Activity Logs, Sync Conflicts, Backups, App Settings, Usage
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS activity_logs_select ON activity_logs;
CREATE POLICY activity_logs_select ON activity_logs FOR SELECT
  USING (is_admin_or_main());

DROP POLICY IF EXISTS activity_logs_insert ON activity_logs;
CREATE POLICY activity_logs_insert ON activity_logs FOR INSERT
  WITH CHECK (
    auth.uid() IS NOT NULL
    AND current_user_role() IS NOT NULL
    AND actor_id = auth.uid()
  );

DROP POLICY IF EXISTS sync_conflicts_select ON sync_conflicts;
CREATE POLICY sync_conflicts_select ON sync_conflicts FOR SELECT
  USING (is_admin_or_main());

DROP POLICY IF EXISTS sync_conflicts_insert ON sync_conflicts;
CREATE POLICY sync_conflicts_insert ON sync_conflicts FOR INSERT
  WITH CHECK (
    auth.uid() IS NOT NULL
    AND current_user_role() IS NOT NULL
    AND reported_by = auth.uid()
  );

DROP POLICY IF EXISTS sync_conflicts_update ON sync_conflicts;
CREATE POLICY sync_conflicts_update ON sync_conflicts FOR UPDATE
  USING (is_admin_or_main())
  WITH CHECK (is_admin_or_main());

DROP POLICY IF EXISTS backups_admin_only ON backups;
CREATE POLICY backups_admin_only ON backups FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

DROP POLICY IF EXISTS app_settings_select ON app_settings;
CREATE POLICY app_settings_select ON app_settings FOR SELECT
  USING (true);

DROP POLICY IF EXISTS app_settings_admin_manage ON app_settings;
CREATE POLICY app_settings_admin_manage ON app_settings FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

DROP POLICY IF EXISTS app_usage_admin_only ON app_usage_weekly;
CREATE POLICY app_usage_admin_only ON app_usage_weekly FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

COMMIT;
