-- Store the minimum/latest app version and expose it only before authentication.
BEGIN;

UPDATE public.app_settings
SET value = jsonb_build_object(
  'min_version_code', COALESCE((value ->> 'min_version_code')::integer, 1),
  'latest_version_code', COALESCE((value ->> 'latest_version_code')::integer, 1),
  'latest_version_name', COALESCE(value ->> 'latest_version_name', '1.0.0'),
  'update_url', COALESCE(value ->> 'update_url', value ->> 'apk_url', ''),
  'sha256', COALESCE(value ->> 'sha256', ''),
  'release_notes', COALESCE(value ->> 'release_notes', '')
)
WHERE key = 'app_release';

ALTER TABLE public.app_settings
  ADD CONSTRAINT app_settings_app_release_value_check
  CHECK (
    key <> 'app_release'
    OR jsonb_typeof(value) = 'object'
    AND (value ? 'min_version_code')
    AND (value ? 'latest_version_code')
    AND (value ->> 'min_version_code') ~ '^[0-9]+$'
    AND (value ->> 'latest_version_code') ~ '^[0-9]+$'
    AND (value ->> 'latest_version_code')::integer >=
        (value ->> 'min_version_code')::integer
  );

DROP POLICY IF EXISTS app_settings_select_nonseasonal ON public.app_settings;
DROP POLICY IF EXISTS app_settings_admin_manage ON public.app_settings;

CREATE POLICY app_settings_select_nonseasonal
ON public.app_settings
FOR SELECT
USING (key NOT IN ('seasonal_logo', 'app_release'));

CREATE POLICY app_settings_select_app_release_anon
ON public.app_settings
FOR SELECT
TO anon
USING (key = 'app_release');

CREATE POLICY app_settings_select_app_release_authenticated
ON public.app_settings
FOR SELECT
TO authenticated
USING (key = 'app_release');

-- Keep Admin writes while excluding SELECT from the old FOR ALL policy.
CREATE POLICY app_settings_admin_write
ON public.app_settings
FOR INSERT
TO authenticated
WITH CHECK (public.is_admin());

CREATE POLICY app_settings_admin_update
ON public.app_settings
FOR UPDATE
TO authenticated
USING (public.is_admin())
WITH CHECK (public.is_admin());

CREATE POLICY app_settings_admin_delete
ON public.app_settings
FOR DELETE
TO authenticated
USING (public.is_admin());

COMMIT;
