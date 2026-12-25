-- Allow a student record to omit the guardian phone number.
-- A non-empty value must still use the existing Algerian phone format.

ALTER TABLE public.students
  ALTER COLUMN guardian_phone DROP NOT NULL;

ALTER TABLE public.students
  DROP CONSTRAINT IF EXISTS students_guardian_phone_check;

ALTER TABLE public.students
  ADD CONSTRAINT students_guardian_phone_check
  CHECK (
    guardian_phone IS NULL
    OR guardian_phone ~ '^0[567][0-9]{8}$'
  );

CREATE OR REPLACE FUNCTION public.append_students_from_csv(p_rows jsonb)
RETURNS SETOF public.students
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_count integer;
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR (public.current_user_role() IN (
    'admin'::public.user_role,
    'main_supervisor'::public.user_role
  )) IS NOT TRUE THEN
    RAISE EXCEPTION 'student import is not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' THEN
    RAISE EXCEPTION 'rows must be a JSON array' USING ERRCODE = '22023';
  END IF;
  v_count := jsonb_array_length(p_rows);
  IF v_count = 0 OR v_count > 500 THEN
    RAISE EXCEPTION 'row count must be between 1 and 500' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_rows) e
             WHERE jsonb_typeof(e) <> 'object') THEN
    RAISE EXCEPTION 'every row must be a JSON object' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(p_rows) e, LATERAL jsonb_object_keys(e) k
    WHERE k NOT IN ('first_name','last_name','birth_date','guardian_name',
                    'guardian_phone','group_id')
  ) THEN
    RAISE EXCEPTION 'unexpected student import field' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_rows) e
    WHERE NOT (e ? 'first_name' AND e ? 'last_name' AND e ? 'birth_date'
      AND e ? 'guardian_name' AND e ? 'guardian_phone' AND e ? 'group_id')
  ) THEN
    RAISE EXCEPTION 'required student import field is missing' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_to_recordset(p_rows) AS r(
      first_name text, last_name text, birth_date date,
      guardian_name text, guardian_phone text, group_id uuid
    )
    WHERE btrim(coalesce(first_name,'')) = ''
      OR btrim(coalesce(last_name,'')) = ''
      OR birth_date IS NULL
      OR btrim(coalesce(guardian_name,'')) = ''
      OR (
        btrim(coalesce(guardian_phone,'')) <> ''
        AND btrim(guardian_phone) !~ '^0[567][0-9]{8}$'
      )
      OR group_id IS NULL OR NOT public.can_access_group(group_id)
  ) THEN
    RAISE EXCEPTION 'one or more rows are invalid or outside the caller scope'
      USING ERRCODE = '42501';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_to_recordset(p_rows) AS r(
      first_name text, last_name text, birth_date date,
      guardian_name text, guardian_phone text, group_id uuid
    )
    GROUP BY btrim(first_name), btrim(last_name), birth_date,
             btrim(guardian_name), NULLIF(btrim(guardian_phone), ''), group_id
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'duplicate row in import payload' USING ERRCODE = '23505';
  END IF;

  RETURN QUERY
  INSERT INTO public.students(
    first_name, last_name, birth_date, guardian_name, guardian_phone, group_id
  )
  SELECT btrim(r.first_name), btrim(r.last_name), r.birth_date,
         btrim(r.guardian_name), NULLIF(btrim(r.guardian_phone), ''), r.group_id
  FROM jsonb_to_recordset(p_rows) AS r(
    first_name text, last_name text, birth_date date,
    guardian_name text, guardian_phone text, group_id uuid
  )
  RETURNING students.*;
END;
$$;

REVOKE ALL ON FUNCTION public.append_students_from_csv(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.append_students_from_csv(jsonb) TO authenticated;
