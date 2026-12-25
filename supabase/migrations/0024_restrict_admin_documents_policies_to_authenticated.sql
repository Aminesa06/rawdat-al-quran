-- Restrict administrative-document Storage policies to authenticated callers.
-- ALTER POLICY preserves each policy's existing USING/WITH CHECK expressions.
-- A missing policy intentionally causes this migration to fail clearly.

ALTER POLICY admin_documents_select
  ON storage.objects
  TO authenticated;

ALTER POLICY admin_documents_insert
  ON storage.objects
  TO authenticated;

ALTER POLICY admin_documents_delete
  ON storage.objects
  TO authenticated;
