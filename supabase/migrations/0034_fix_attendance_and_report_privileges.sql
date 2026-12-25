-- 0034: صلاحيات الحضور وأرشفة التقارير، وتسجيل المشرف الثانوي أثناء الحصة.
BEGIN;

-- تعديل سجل حضور موجود (RLS تبقى هي المتحكمة في الصفوف).
GRANT UPDATE ON TABLE public.attendance TO authenticated;

-- أرشفة التقرير (سياسة reports_manage تحصرها في الأدمن).
GRANT INSERT ON TABLE public.reports TO authenticated;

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
          OR (is_secondary_supervisor_of(s.group_id)
              AND (is_session_open_now(s.id) OR is_session_ended_now(s.id)))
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
        OR (is_secondary_supervisor_of(s.group_id)
              AND (is_session_open_now(s.id) OR is_session_ended_now(s.id)))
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
          OR (is_secondary_supervisor_of(s.group_id)
              AND (is_session_open_now(s.id) OR is_session_ended_now(s.id)))
        )
    )
  );

COMMIT;
