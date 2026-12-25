-- Private storage isolated from the reports bucket.
INSERT INTO storage.buckets (id, name, public)
VALUES ('admin_documents', 'admin_documents', false)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS admin_documents_select ON storage.objects;
CREATE POLICY admin_documents_select ON storage.objects FOR SELECT
USING (
  bucket_id = 'admin_documents' AND EXISTS (
    SELECT 1 FROM public.documents d
    WHERE d.storage_path = storage.objects.name
      AND (
        public.is_admin_or_main()
        OR d.target_scope = 'all'
        OR (d.target_scope = 'users' AND auth.uid() = ANY(d.target_ids))
        OR (d.target_scope = 'groups' AND EXISTS (
          SELECT 1 FROM unnest(d.target_ids) AS gid WHERE public.can_access_group(gid)
        ))
      )
  )
);

DROP POLICY IF EXISTS admin_documents_insert ON storage.objects;
CREATE POLICY admin_documents_insert ON storage.objects FOR INSERT
WITH CHECK (
  bucket_id = 'admin_documents'
  AND public.is_admin_or_main()
  AND name LIKE 'admin-documents/' || auth.uid()::text || '/%'
);

DROP POLICY IF EXISTS admin_documents_delete ON storage.objects;
CREATE POLICY admin_documents_delete ON storage.objects FOR DELETE
USING (
  bucket_id = 'admin_documents'
  AND public.is_admin_or_main()
  AND name LIKE 'admin-documents/%'
);
