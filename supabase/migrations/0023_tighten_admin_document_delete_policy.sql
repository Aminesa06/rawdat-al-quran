DROP POLICY IF EXISTS admin_documents_delete ON storage.objects;
CREATE POLICY admin_documents_delete ON storage.objects FOR DELETE
USING (
  bucket_id = 'admin_documents'
  AND public.is_admin_or_main()
  AND EXISTS (
    SELECT 1 FROM public.documents d
    WHERE d.storage_path = storage.objects.name
  )
);
