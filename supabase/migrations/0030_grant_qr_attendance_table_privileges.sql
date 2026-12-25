-- Grant the table privileges required by SECURITY INVOKER QR attendance.
-- RLS policies remain responsible for row-level authorization.

GRANT SELECT, INSERT
ON TABLE public.attendance
TO authenticated;
