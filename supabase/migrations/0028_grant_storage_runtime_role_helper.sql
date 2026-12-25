-- 0028: Restore the helper-function EXECUTE privilege required by the
-- Storage runtime when it invokes the report authorization probe.
-- This does not change function ownership and does not grant access to
-- PUBLIC or anon.

GRANT EXECUTE ON FUNCTION public.current_user_role()
  TO supabase_storage_admin;
