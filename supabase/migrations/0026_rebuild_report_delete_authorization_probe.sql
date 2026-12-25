-- Cloud-compatible rebuild of the read-only report delete authorization probe.
-- Ownership is intentionally left unchanged. CREATE OR REPLACE creates the
-- function with the migration executor as owner when it does not exist, and
-- preserves the existing owner when it already exists.

CREATE OR REPLACE FUNCTION public.authorize_report_delete_candidates(
  p_bucket_id text,
  p_names text[],
  p_versions text[]
)
RETURNS TABLE(object_name text, object_version text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
  WITH input_rows AS (
    SELECT item.object_name, item.object_version
    FROM unnest(p_names, p_versions)
      AS item(object_name, object_version)
  ),
  input_validation AS (
    SELECT
      p_bucket_id = 'reports'
      AND p_names IS NOT NULL
      AND p_versions IS NOT NULL
      AND cardinality(p_names) > 0
      AND cardinality(p_names) <= 500
      AND cardinality(p_names) = cardinality(p_versions)
      AND NOT EXISTS (
        SELECT 1
        FROM input_rows
        WHERE object_name IS NULL
           OR object_name = ''
           OR object_version IS NULL
           OR object_version = ''
      )
      AND NOT EXISTS (
        SELECT 1
        FROM input_rows
        GROUP BY object_name, object_version
        HAVING count(*) > 1
      ) AS is_valid
  )
  SELECT objects.name, objects.version
  FROM input_rows
  CROSS JOIN input_validation
  JOIN storage.objects AS objects
    ON objects.name = input_rows.object_name
   AND objects.version = input_rows.object_version
  WHERE input_validation.is_valid
    AND public.current_user_role() = 'admin'::public.user_role
    AND objects.bucket_id = p_bucket_id
    AND objects.bucket_id = 'reports'
    AND objects.name ~ '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$';
$$;

REVOKE ALL ON FUNCTION public.authorize_report_delete_candidates(
  text, text[], text[]
) FROM PUBLIC;

REVOKE ALL ON FUNCTION public.authorize_report_delete_candidates(
  text, text[], text[]
) FROM anon;

REVOKE ALL ON FUNCTION public.authorize_report_delete_candidates(
  text, text[], text[]
) FROM supabase_storage_admin;

GRANT EXECUTE ON FUNCTION public.authorize_report_delete_candidates(
  text, text[], text[]
) TO authenticated;

GRANT EXECUTE ON FUNCTION public.authorize_report_delete_candidates(text, text[], text[]) TO supabase_storage_admin;
