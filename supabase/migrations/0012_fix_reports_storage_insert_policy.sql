-- ============================================================================
-- 0012: Fix reports Storage INSERT group-path ownership check
--
-- Replaces only the INSERT policy. SELECT and DELETE policies are unchanged.
-- ============================================================================

DROP POLICY IF EXISTS reports_storage_insert_admin ON storage.objects;

CREATE POLICY reports_storage_insert_admin ON storage.objects
FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'reports'
  AND public.current_user_role() = 'admin'::public.user_role
  AND name ~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'
  AND (
    split_part(name, '/', 2) = 'school'
    OR EXISTS (
      SELECT 1
      FROM public.groups g
      WHERE g.id::text = split_part(storage.objects.name, '/', 2)
    )
  )
);
