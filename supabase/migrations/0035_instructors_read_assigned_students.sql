-- Allow active instructors to read students in their assigned groups.
-- This intentionally exposes the existing students columns, including guardian
-- contact fields, to an assigned instructor. Review this data exposure before
-- applying the migration if the product policy requires field-level masking.
CREATE POLICY instructors_read_assigned_students
ON public.students
FOR SELECT
TO authenticated
USING (
  deleted_at IS NULL
  AND EXISTS (
    SELECT 1
    FROM public.group_instructors gi
    JOIN public.profiles p ON p.id = gi.instructor_id
    WHERE gi.group_id = students.group_id
      AND gi.instructor_id = auth.uid()
      AND p.is_active
  )
);
