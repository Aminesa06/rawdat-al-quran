# Local Supabase Storage runtime patch

This directory contains the validated runtime patch for Supabase Storage API
`public.ecr.aws/supabase/storage-api:v1.112.4`.

The patch is intentionally limited to the compiled runtime files:

- `object.js`: uses `authorizeReportDeleteCandidates` for `reports` single and
  bulk delete authorization, while retaining the original paths for other
  buckets and the existing `superUserDb` delete operations.
- `pg.js`: provides `authorizeReportDeleteCandidates` and retains the original
  `DELETE ... RETURNING` behavior for actual database deletes.

No SQL, migrations, RLS policies, bucket settings, Flutter code, or dependencies
are changed by this directory.

## Build and verify

Run from the repository root, with the existing local image available:

```powershell
docker build --pull=false `
  -t rawdat-al-quran/storage-api:v1.112.4-local `
  .\supabase\storage-runtime

powershell -NoProfile -ExecutionPolicy Bypass -File `
  .\supabase\storage-runtime\verify-runtime.ps1
```

The Dockerfile also runs `node --check` for both files. The verifier checks the
authorization method, the `reports` single/bulk branches, the original paths
for other buckets, the actual delete calls, `RETURNING`, and absence of the
temporary diagnostic/barrier markers.

## Important Supabase CLI limitation

The local Supabase CLI configuration in this project does not expose a custom
Storage image setting, and `supabase start` has no image override flag. It will
continue to refer to the official `storage-api:v1.112.4` service definition.
Therefore building the image above does **not** by itself replace the currently
running CLI service, and this repository does not claim that a later
`supabase start` will select the local image automatically.

Do not remove the existing container or retag the official image as a shortcut.
To make the patch part of a reproducible deployment, use a reviewed compose
orchestrator that explicitly sets its Storage service image to
`rawdat-al-quran/storage-api:v1.112.4-local`, while preserving the generated
Supabase environment, network, volumes, healthcheck, and service dependencies.
That orchestration is deliberately not invented here because the CLI-generated
compose definition is not a project-controlled file.

The current container remains the rollback point. The image build and static
verification do not alter it, its volume, or the local database.
