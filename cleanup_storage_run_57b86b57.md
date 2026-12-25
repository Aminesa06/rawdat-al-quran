# Cleanup plan — run `57b86b57`

## Existing script review

`supabase/tests/cleanup_storage_test_fixtures.ps1` required `-ConfirmLocalCleanup` before doing anything, but it did not provide a default dry-run preflight. It read only the main state and run manifest, did not load the two report-probe Admin manifests, did not compare live database/Storage/Auth resources in both directions, and did not inspect dependent rows or non-internal triggers. It also assumed every Storage object was in `reports`, did not maintain an execution log for safe partial reruns, and did not validate the required resource counts before deletion.

## New script

The new file is:

`supabase/tests/cleanup_storage_run_57b86b57.ps1`

It is separate from the original. Its default mode is read-only preflight. It requires the exact local API endpoint (`http://127.0.0.1:54321` or `http://localhost:54321`), validates the fixed run ID and fixture marker, reads only the three approved manifest sources, and rejects backup files. It discovers the local PostgreSQL container by the Supabase project label and requires the mapped local port `54322`.

The preflight uses a read-only PostgreSQL transaction, compares expected and actual resources in both directions, checks reports, Storage objects, Auth users, profiles, groups, assignments, dependent tables, and non-internal triggers, and enforces the expected counts (54 reports, 54 live-created objects split as 51 `reports` and 3 `admin_documents`, 7 users, 2 groups, and 1 assignment). It stops before deletion on any mismatch or dependency blocker.

Only `-Execute` enables deletion. The execution order is Storage API objects, report metadata, assignment, groups, profiles, and Auth users. Each successful deletion is verified by a subsequent read; Storage absence accepts only an explicit 404 (or Storage's 400 response carrying `statusCode=404`), while REST absence requires HTTP 200 with an empty JSON array. An execution log is written only in execute mode after the preflight passes and is updated after each verified deletion, so a later run can distinguish a previously completed deletion from an unverified missing resource. UUID lists passed to the read-only SQL are emitted as individually quoted SQL literals, avoiding ambiguous array-cast behavior.

## Dry-run command

From the project directory, with `SUPABASE_LOCAL_SECRET_KEY` set in the current PowerShell process:

```powershell
.\supabase\tests\cleanup_storage_run_57b86b57.ps1
```

This command performs the preflight only and must print `DRY RUN: preflight passed; no deletion was performed` before any execute-mode decision is considered. The execute form exists but was not run in this task:

```powershell
.\supabase\tests\cleanup_storage_run_57b86b57.ps1 -Execute
```

No cleanup script, test, HTTP write, SQL write, migration, or database mutation was executed while preparing this file.

## Verification performed

- PowerShell parser validation of the new script: **PASS**.
- Original cleanup script: **not modified**.
- New cleanup script: **not executed**.
- Dry run, SQL query, Storage API, Auth API, deletion, and cleanup: **NOT RUN by design**.

## Follow-up parser diagnosis

The manifest counts are consistent: 54 report paths, 60 total object records, 54 `created` objects (51 in `reports` and 3 in `admin_documents`), 5 main users plus 2 probe users, and 1 assignment. The blocking condition was caused by treating the main manifest's `assignments` JSON array as a property bag. The script now reads the first array element directly, so `group_id` and `instructor_id` are taken from the actual manifest record. PowerShell parser validation after this correction: **PASS**. The cleanup script itself remains **NOT RUN**.

## Admin-token correction

The local Storage runtime evaluates `auth.uid()`, so the management key cannot authorize report-object deletion as a user. The execute path now identifies an active Admin from the two approved probe manifests, rotates that synthetic user's password in memory only, signs in locally, and uses the resulting user token only for `reports` object deletion. `admin_documents` and all verification requests continue to use the local management key. No token or temporary password is written to a file or printed.

The pre-existing execution log was checked: all deletion lists contain zero entries. A Dry Run attempt in this Codex session stopped safely at the local-key guard because `SUPABASE_LOCAL_SECRET_KEY` was not available. No HTTP request, password rotation, deletion, or database change occurred.

The Admin authentication block is conditional: it runs only while at least one unlogged `reports` object still requires deletion. If the `reports` phase was already fully recorded in the execution log, a rerun does not require an active probe Profile or rotate a password again. Parser validation after this change: **PASS**.

