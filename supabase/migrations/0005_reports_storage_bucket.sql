-- ============================================================================
-- 0005: Private Storage Bucket & Policies for Archived Reports
-- ============================================================================

INSERT INTO storage.buckets (id, name, public)
VALUES ('reports', 'reports', false)
ON CONFLICT (id) DO UPDATE SET public = false;

-- Upload: Admin only
DROP POLICY IF EXISTS reports_storage_insert_admin ON storage.objects;

CREATE POLICY reports_storage_insert_admin ON storage.objects
FOR INSERT TO authenticated
WITH CHECK (
    bucket_id = 'reports'
    AND is_admin()
);

-- Delete: Admin only (supports cleanup if DB insert fails)
DROP POLICY IF EXISTS reports_storage_delete_admin ON storage.objects;

CREATE POLICY reports_storage_delete_admin ON storage.objects
FOR DELETE TO authenticated
USING (
    bucket_id = 'reports'
    AND is_admin()
);

-- Read/Download: Must have a matching record in public.reports;
-- Admin & Main Supervisor, or Secondary Supervisor for assigned group reports
DROP POLICY IF EXISTS reports_storage_select ON storage.objects;

CREATE POLICY reports_storage_select ON storage.objects
FOR SELECT TO authenticated
USING (
    bucket_id = 'reports'
    AND EXISTS (
        SELECT 1
        FROM public.reports r
        WHERE r.storage_path = storage.objects.name
        AND (
            is_admin_or_main()
            OR (
                r.group_id IS NOT NULL
                AND is_secondary_supervisor_of(r.group_id)
            )
        )
    )
);