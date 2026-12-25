-- 0029: Preserve the explicit table privilege required by the reports
-- Storage authorization/read path.
-- This grants SELECT only to authenticated and does not alter RLS or any
-- reports policy.

GRANT SELECT ON TABLE public.reports
  TO authenticated;
