-- Enforce the administrative-document upload limit at Storage runtime.
-- Flutter validates the same limit, but server-side enforcement is required
-- because Storage can also be accessed outside the Flutter client.

BEGIN;

DO $$
DECLARE
  v_updated_rows integer;
BEGIN
  UPDATE storage.buckets
  SET file_size_limit = 10485760
  WHERE id = 'admin_documents';

  GET DIAGNOSTICS v_updated_rows = ROW_COUNT;

  IF v_updated_rows <> 1 THEN
    RAISE EXCEPTION
      'Expected exactly one admin_documents bucket, updated % rows',
      v_updated_rows;
  END IF;
END
$$;

COMMIT;
