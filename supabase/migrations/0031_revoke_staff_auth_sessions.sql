-- Revoke refreshable Auth sessions after a staff password reset.
-- The function is SECURITY DEFINER so the Edge Function can invoke it with
-- the service_role JWT without exposing auth.sessions to client roles.
-- Existing access JWTs may remain valid until auth.jwt_expiry (currently 3600s).

CREATE OR REPLACE FUNCTION public.revoke_staff_auth_sessions(p_user_id uuid)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
  v_deleted bigint;
BEGIN
  DELETE FROM auth.sessions
  WHERE user_id = p_user_id;

  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  RETURN v_deleted;
END;
$$;

REVOKE ALL ON FUNCTION public.revoke_staff_auth_sessions(uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.revoke_staff_auth_sessions(uuid)
  TO service_role;
