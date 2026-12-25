with u as (select unnest(array[
  'a0215466-a113-4bd2-802c-7f7da550180b', -- admin
  '0b2c8c33-e30e-467e-9dce-8a9f2c562d2a', -- main
  'dda0dd7c-0a12-4c82-930d-62b4237d091b', -- secondary
  'a2b98820-c8bc-4ea7-81cb-e7cabd545a88', -- instructor
  '7853380f-d61a-444c-9e5b-c63993da5325', -- inactive
  'e6a7c1ef-4d73-4e7a-b877-046d95af380e', -- probe admin
  'eacbfe21-f61f-45ac-ace6-2092a0bb8cd7'  -- probe admin
]::uuid[]) as id),
g as (select unnest(array[
  '2c4ef050-c60e-4553-975c-64e5971728d2', -- owned
  '7864f5bb-eca0-4fc7-bf55-41a50a231ef7'  -- other
]::uuid[]) as id)
select 'profiles' as ref, count(*) from profiles where id in (select id from u)
union all select 'documents.uploaded_by', count(*) from documents where uploaded_by in (select id from u)
union all select 'sessions', count(*) from sessions where created_by in (select id from u) or group_id in (select id from g)
union all select 'weekly_schedules', count(*) from weekly_schedules where created_by in (select id from u) or group_id in (select id from g)
union all select 'attendance', count(*) from attendance where recorded_by in (select id from u) or updated_by in (select id from u)
union all select 'activity_attendance', count(*) from activity_attendance where recorded_by in (select id from u)
union all select 'memorization_records', count(*) from memorization_records where recorded_by in (select id from u)
union all select 'student_ratings', count(*) from student_ratings where rated_by in (select id from u)
union all select 'student_notes', count(*) from student_notes where author_id in (select id from u)
union all select 'student_history', count(*) from student_history where changed_by in (select id from u)
union all select 'student_transfers', count(*) from student_transfers where transferred_by in (select id from u) or to_group_id in (select id from g) or from_group_id in (select id from g)
union all select 'school_activities', count(*) from school_activities where created_by in (select id from u)
union all select 'announcements', count(*) from announcements where created_by in (select id from u)
union all select 'staff_account_requests', count(*) from staff_account_requests where created_by in (select id from u) or auth_user_id in (select id from u)
union all select 'students', count(*) from students where group_id in (select id from g)
union all select 'group_instructors', count(*) from group_instructors where instructor_id in (select id from u) or group_id in (select id from g)
union all select 'groups.secondary_supervisor_id', count(*) from groups where secondary_supervisor_id in (select id from u)
union all select 'reports', count(*) from reports where generated_by in (select id from u) or group_id in (select id from g)
union all select 'user_devices', count(*) from user_devices where user_id in (select id from u)
union all select 'notifications', count(*) from notifications where user_id in (select id from u)
union all select 'sync_conflicts', count(*) from sync_conflicts where reported_by in (select id from u) or resolved_by in (select id from u)
union all select 'activity_logs', count(*) from activity_logs where actor_id in (select id from u)
union all select 'backups', count(*) from backups where created_by in (select id from u)
union all select 'app_settings', count(*) from app_settings where updated_by in (select id from u);