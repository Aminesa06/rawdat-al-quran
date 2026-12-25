-- 0037: Store and protect the centrally selected seasonal logo name.
-- This migration is proposed only; it has not been applied.

BEGIN;

-- The previous seasonal_logo payload was unused by application code and could
-- contain URL/date fields. Replace it with the first valid name-only value.
INSERT INTO public.app_settings (key, value)
VALUES ('seasonal_logo', '"normal"'::jsonb)
ON CONFLICT (key) DO UPDATE
SET value = '"normal"'::jsonb,
    updated_by = NULL,
    updated_at = now();

ALTER TABLE public.app_settings
  ADD CONSTRAINT app_settings_seasonal_logo_value_check
  CHECK (
    key <> 'seasonal_logo'
    OR value IN ('"normal"'::jsonb, '"ramadan"'::jsonb, '"eid"'::jsonb)
  );

-- The old permissive policy would still allow seasonal_logo through OR
-- semantics, so it must be replaced rather than supplemented.
DROP POLICY IF EXISTS app_settings_select ON public.app_settings;

-- Preserve the previous public-read behavior for every other setting.
CREATE POLICY app_settings_select_nonseasonal
ON public.app_settings
FOR SELECT
USING (key <> 'seasonal_logo');

-- Seasonal logo is readable only by an authenticated user whose active
-- profile is recognized by current_user_role().
CREATE POLICY app_settings_select_seasonal_logo_authenticated
ON public.app_settings
FOR SELECT
TO authenticated
USING (
  key = 'seasonal_logo'
  AND public.current_user_role() IS NOT NULL
);

COMMIT;
