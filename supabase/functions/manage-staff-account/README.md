# manage-staff-account

Local-only design/validation notes for the staff account management function.

## Local serving

Run from the project directory after the local Supabase stack is running:

```text
supabase functions serve manage-staff-account --env-file supabase/.env.local
```

The env file must be local-only and must not be committed. The function also
requires the standard local `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and
`SUPABASE_SERVICE_ROLE_KEY` values supplied by the local Supabase runtime. The
Service Role key is read only by the function runtime and must never be placed
in Flutter or printed.

## Supported actions

- `create`: Admin may create `main_supervisor`, `secondary_supervisor`, or
  `instructor`. Main Supervisor may create only `instructor` or
  `secondary_supervisor`. Admin creation and role escalation are rejected.
- `update_instructor_name`: updates only `full_name` for an active Instructor.
  Secondary Supervisor additionally must have the Instructor assigned to one of
  the Secondary Supervisor's groups.
- `reset_password`: Admin may target Main Supervisor, Secondary Supervisor, or
  Instructor. Main Supervisor may target Secondary Supervisor or Instructor.
  Admin targets and self-targeting are rejected. The function changes the Auth
  password, increments `profiles.session_version`, and calls the
  `revoke_staff_auth_sessions` RPC with the service-role client.

The local `supabase/config.jsonc` sets `auth.jwt_expiry` to `3600` seconds.
Therefore an already-issued access token may remain valid until it expires;
revoking `auth.sessions` prevents refreshable sessions from continuing, but is
not an instantaneous access-token revocation guarantee.

## Manual local test matrix

Use local JWTs only and do not print them. Test at minimum:

1. Admin creates Instructor: success.
2. Admin/Main creates Secondary Supervisor: success.
3. Admin/Main requests role `admin`: 403.
4. Secondary requests create: 403.
5. Instructor requests any action: 403.
6. Secondary updates an Instructor in scope: success.
7. Secondary updates an Instructor outside scope: 403.
8. Secondary sends role, username, status, or session_version fields: they are
   ignored by the update action and cannot be changed.
9. Repeat the same create request with the same `idempotency_key`: replay the
   completed profile instead of creating another Auth user.
10. Force a local Profile/assignment failure and verify that only the Auth user
    created by that request is compensated.

The function is not a production deployment declaration. It must be deployed
to the intended Supabase project and its secrets configured separately before
the Flutter client can use it outside the local environment.
