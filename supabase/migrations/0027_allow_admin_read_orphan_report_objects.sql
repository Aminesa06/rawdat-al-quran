-- 0027: Allow Admins to read valid orphaned report objects for deletion.
-- This is intentionally separate from reports_storage_select, which requires
-- a matching public.reports row for normal report reads.
-- The additional SELECT policy lets an Admin inspect a matching PDF object
-- even when its public.reports row is missing, so Storage can delete orphaned
-- report files through the existing reports_storage_delete_admin policy.

CREATE POLICY reports_storage_select_admin
ON storage.objects
FOR SELECT
TO authenticated
USING (
    bucket_id = 'reports'
    AND public.current_user_role() = 'admin'::public.user_role
    AND name ~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'
);
