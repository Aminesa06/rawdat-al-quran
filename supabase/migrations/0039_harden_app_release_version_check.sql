-- Keep app_release version fields numeric and ordered.
ALTER TABLE public.app_settings
  DROP CONSTRAINT IF EXISTS app_settings_app_release_value_check;

ALTER TABLE public.app_settings
  ADD CONSTRAINT app_settings_app_release_value_check CHECK (
    CASE WHEN key <> 'app_release' THEN true
    ELSE COALESCE(
      jsonb_typeof(value->'min_version_code') = 'number'
      AND jsonb_typeof(value->'latest_version_code') = 'number'
      AND (value->>'min_version_code') ~ '^[0-9]+$'
      AND (value->>'latest_version_code') ~ '^[0-9]+$'
      AND (value->>'latest_version_code')::numeric >=
          (value->>'min_version_code')::numeric,
      false
    )
    END
  );
