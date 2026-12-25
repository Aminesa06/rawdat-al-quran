BEGIN;
INSERT INTO auth.users (id, email, aud, role, encrypted_password, email_confirmed_at)
VALUES
 ('a0000037-0000-4000-8000-000000000001','seasonal-admin@example.invalid','authenticated','authenticated','x',now()),
 ('a0000037-0000-4000-8000-000000000002','seasonal-inactive@example.invalid','authenticated','authenticated','x',now()),
 ('a0000037-0000-4000-8000-000000000003','seasonal-main@example.invalid','authenticated','authenticated','x',now()),
 ('a0000037-0000-4000-8000-000000000004','seasonal-secondary@example.invalid','authenticated','authenticated','x',now()),
 ('a0000037-0000-4000-8000-000000000005','seasonal-instructor@example.invalid','authenticated','authenticated','x',now())
ON CONFLICT (id) DO NOTHING;
INSERT INTO public.profiles (id, username, full_name, role, is_active)
VALUES
 ('a0000037-0000-4000-8000-000000000001','seasonal_admin_37','Seasonal Admin','admin',true),
 ('a0000037-0000-4000-8000-000000000002','seasonal_inactive_37','Inactive Admin','admin',false),
 ('a0000037-0000-4000-8000-000000000003','seasonal_main_37','Main Supervisor','main_supervisor',true),
 ('a0000037-0000-4000-8000-000000000004','seasonal_secondary_37','Secondary Supervisor','secondary_supervisor',true),
 ('a0000037-0000-4000-8000-000000000005','seasonal_instructor_37','Instructor','instructor',true)
ON CONFLICT (id) DO NOTHING;
COMMIT;
