-- ============================================================================
-- Private reports Storage bucket and role-scoped object policies
-- ============================================================================

INSERT INTO storage.buckets (id, name, public)
VALUES ('reports', 'reports', false)
ON CONFLICT (id) DO UPDATE SET public = false;

DROP POLICY IF EXISTS reports_storage_select ON storage.objects;
CREATE POLICY reports_storage_select ON storage.objects
FOR SELECT TO authenticated
USING (
  bucket_id = 'reports'
  AND name ~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'
  AND (
    public.is_admin_or_main()
    OR (
      public.current_user_role() = 'secondary_supervisor'::public.user_role
      AND EXISTS (
        SELECT 1
        FROM public.groups g
        WHERE g.id::text = split_part(name, '/', 2)
          AND public.is_secondary_supervisor_of(g.id)
      )
    )
  )
);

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
      SELECT 1 FROM public.groups g
      WHERE g.id::text = split_part(name, '/', 2)
    )
  )
);

DROP POLICY IF EXISTS reports_storage_delete_admin ON storage.objects;
CREATE POLICY reports_storage_delete_admin ON storage.objects
FOR DELETE TO authenticated
USING (
  bucket_id = 'reports'
  AND public.current_user_role() = 'admin'::public.user_role
  AND name ~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'
);

