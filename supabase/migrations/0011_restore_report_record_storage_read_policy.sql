-- ============================================================================
-- 0011: Restore report-row ownership for reports Storage reads
--
-- Upload and delete remain Admin-only. Upload intentionally does not require a
-- report row because the Flutter flow uploads the PDF before inserting it.
-- Reads require the matching public.reports row created by that flow.
-- ============================================================================

DROP POLICY IF EXISTS reports_storage_select ON storage.objects;

CREATE POLICY reports_storage_select ON storage.objects
FOR SELECT TO authenticated
USING (
  bucket_id = 'reports'
  AND name ~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'
  AND EXISTS (
    SELECT 1
    FROM public.reports r
    WHERE r.storage_path = storage.objects.name
      AND (
        public.is_admin_or_main()
        OR (
          public.current_user_role() = 'secondary_supervisor'::public.user_role
          AND r.group_id IS NOT NULL
          AND public.is_secondary_supervisor_of(r.group_id)
        )
      )
  )
);
