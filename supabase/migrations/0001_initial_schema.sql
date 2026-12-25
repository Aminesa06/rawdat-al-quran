-- ============================================================================
-- مدرسة روضة القرآن (صدقة جارية للشيخ موسى عڨاڨنة رحمه الله)
-- Initial PostgreSQL Schema for Supabase
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "btree_gist";

-- ----------------------------------------------------------------------------
-- 1. Enums
-- ----------------------------------------------------------------------------
CREATE TYPE user_role AS ENUM (
  'admin',
  'main_supervisor',
  'secondary_supervisor',
  'instructor'
);

CREATE TYPE group_gender AS ENUM ('male', 'female');

CREATE TYPE instructor_role_type AS ENUM ('primary', 'assistant');

CREATE TYPE session_type AS ENUM ('memorization', 'activity', 'other');

CREATE TYPE attendance_status AS ENUM ('present', 'absent');

CREATE TYPE attendance_source AS ENUM ('manual', 'qr');

CREATE TYPE target_scope AS ENUM ('all', 'groups', 'users');

CREATE TYPE report_period_type AS ENUM ('monthly', 'annual', 'custom');

CREATE TYPE conflict_status AS ENUM ('pending', 'resolved');

CREATE TYPE backup_status AS ENUM ('success', 'failed');

-- ----------------------------------------------------------------------------
-- 2. Sequences & Helper Functions
-- ----------------------------------------------------------------------------
CREATE SEQUENCE IF NOT EXISTS student_code_seq START 1;

CREATE OR REPLACE FUNCTION generate_student_code()
RETURNS TEXT
LANGUAGE plpgsql
AS $$
BEGIN
  RETURN 'STU-' || LPAD(nextval('student_code_seq')::TEXT, 6, '0');
END;
$$;

CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

-- ----------------------------------------------------------------------------
-- 3. Core Tables
-- ----------------------------------------------------------------------------
CREATE TABLE profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  username TEXT NOT NULL UNIQUE,
  full_name TEXT NOT NULL,
  role user_role NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT true,
  session_version INTEGER NOT NULL DEFAULT 1,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TRIGGER trg_profiles_updated_at
  BEFORE UPDATE ON profiles
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE user_devices (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  fcm_token TEXT NOT NULL,
  session_version INTEGER NOT NULL DEFAULT 1,
  platform TEXT NOT NULL DEFAULT 'android',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (user_id, fcm_token)
);

CREATE TABLE groups (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL UNIQUE,
  gender group_gender NOT NULL,
  secondary_supervisor_id UUID REFERENCES profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TRIGGER trg_groups_updated_at
  BEFORE UPDATE ON groups
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE group_instructors (
  group_id UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
  instructor_id UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  role_type instructor_role_type NOT NULL DEFAULT 'primary',
  assigned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (group_id, instructor_id)
);

CREATE TABLE students (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_code TEXT NOT NULL UNIQUE DEFAULT generate_student_code(),
  first_name TEXT NOT NULL,
  last_name TEXT NOT NULL,
  birth_date DATE NOT NULL,
  guardian_name TEXT NOT NULL,
  guardian_phone TEXT NOT NULL CHECK (guardian_phone ~ '^0[567][0-9]{8}$'),
  group_id UUID NOT NULL REFERENCES groups(id) ON DELETE RESTRICT,
  is_active BOOLEAN NOT NULL DEFAULT true,
  deleted_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TRIGGER trg_students_updated_at
  BEFORE UPDATE ON students
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE student_transfers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  from_group_id UUID REFERENCES groups(id) ON DELETE SET NULL,
  to_group_id UUID NOT NULL REFERENCES groups(id) ON DELETE RESTRICT,
  transferred_by UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  transferred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  notes TEXT
);

CREATE TABLE student_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  snapshot JSONB NOT NULL,
  change_type TEXT NOT NULL,
  changed_by UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  changed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 4. Scheduling & Sessions
-- ----------------------------------------------------------------------------
CREATE TABLE weekly_schedules (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
  week_start_date DATE NOT NULL,
  copied_from_week_id UUID REFERENCES weekly_schedules(id) ON DELETE SET NULL,
  created_by UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (group_id, week_start_date)
);

CREATE TABLE sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  weekly_schedule_id UUID REFERENCES weekly_schedules(id) ON DELETE SET NULL,
  group_id UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
  session_type session_type NOT NULL,
  allowed_ops JSONB NOT NULL DEFAULT '{"attendance": true, "memorization": true, "rating": true}'::jsonb,
  session_date DATE NOT NULL,
  start_time TIME NOT NULL,
  end_time TIME NOT NULL,
  is_exceptional BOOLEAN NOT NULL DEFAULT false,
  created_by UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (end_time > start_time)
);

CREATE TRIGGER trg_sessions_updated_at
  BEFORE UPDATE ON sessions
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- Concurrency-safe exclusion constraint: prevents overlapping sessions in the same group
-- even under simultaneous transactions (READ COMMITTED).
ALTER TABLE sessions
  ADD CONSTRAINT no_overlapping_group_sessions
  EXCLUDE USING gist (
    group_id WITH =,
    tsrange((session_date + start_time), (session_date + end_time), '[)') WITH &&
  );

-- ----------------------------------------------------------------------------
-- 5. Attendance, Memorization, Ratings & Notes
-- ----------------------------------------------------------------------------
CREATE TABLE attendance (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id UUID NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  student_id UUID NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  status attendance_status NOT NULL,
  source attendance_source NOT NULL DEFAULT 'manual',
  absence_note TEXT,
  recorded_by UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  recorded_at_device TIMESTAMPTZ NOT NULL,
  synced_at_server TIMESTAMPTZ NOT NULL DEFAULT now(),
  is_late_entry BOOLEAN NOT NULL DEFAULT false,
  updated_by UUID REFERENCES profiles(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (session_id, student_id)
);

CREATE TRIGGER trg_attendance_updated_at
  BEFORE UPDATE ON attendance
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE memorization_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id UUID NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  student_id UUID NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  surah_number INTEGER NOT NULL CHECK (surah_number BETWEEN 1 AND 114),
  ayah_from INTEGER NOT NULL CHECK (ayah_from >= 1),
  ayah_to INTEGER NOT NULL CHECK (ayah_to >= ayah_from),
  page_number INTEGER NOT NULL CHECK (page_number BETWEEN 1 AND 604),
  recorded_by UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  recorded_at_device TIMESTAMPTZ NOT NULL,
  synced_at_server TIMESTAMPTZ NOT NULL DEFAULT now(),
  is_late_entry BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE student_ratings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id UUID NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
  student_id UUID NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  stars INTEGER NOT NULL CHECK (stars BETWEEN 1 AND 5),
  comment TEXT,
  rated_by UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  recorded_at_device TIMESTAMPTZ NOT NULL,
  synced_at_server TIMESTAMPTZ NOT NULL DEFAULT now(),
  is_late_entry BOOLEAN NOT NULL DEFAULT false,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (session_id, student_id)
);

CREATE TRIGGER trg_student_ratings_updated_at
  BEFORE UPDATE ON student_ratings
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE student_notes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  author_id UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  content TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TRIGGER trg_student_notes_updated_at
  BEFORE UPDATE ON student_notes
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ----------------------------------------------------------------------------
-- 6. Communication, Documents, Activities, Notifications & Reports
-- ----------------------------------------------------------------------------
CREATE TABLE announcements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  target_scope target_scope NOT NULL DEFAULT 'all',
  target_ids UUID[] NOT NULL DEFAULT '{}',
  is_pinned BOOLEAN NOT NULL DEFAULT false,
  publish_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ NOT NULL,
  created_by UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE documents (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  storage_path TEXT NOT NULL,
  target_scope target_scope NOT NULL DEFAULT 'all',
  target_ids UUID[] NOT NULL DEFAULT '{}',
  uploaded_by UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE school_activities (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  activity_type TEXT NOT NULL,
  activity_date DATE NOT NULL,
  start_time TIME,
  end_time TIME,
  location TEXT,
  target_group_ids UUID[] NOT NULL DEFAULT '{}',
  created_by UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TRIGGER trg_school_activities_updated_at
  BEFORE UPDATE ON school_activities
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE activity_attendance (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  activity_id UUID NOT NULL REFERENCES school_activities(id) ON DELETE CASCADE,
  student_id UUID NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  status attendance_status NOT NULL,
  recorded_by UUID NOT NULL REFERENCES profiles(id) ON DELETE RESTRICT,
  recorded_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (activity_id, student_id)
);

CREATE TABLE notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  type TEXT NOT NULL,
  reference_id UUID,
  is_read BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  report_type report_period_type NOT NULL,
  period_start DATE NOT NULL,
  period_end DATE NOT NULL,
  group_id UUID REFERENCES groups(id) ON DELETE SET NULL,
  storage_path TEXT,
  summary_data JSONB NOT NULL DEFAULT '{}'::jsonb,
  generated_by UUID REFERENCES profiles(id) ON DELETE SET NULL,
  is_auto BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 7. Audit, Sync Conflicts, Backups & App Settings
-- ----------------------------------------------------------------------------
CREATE TABLE activity_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id UUID REFERENCES profiles(id) ON DELETE SET NULL,
  actor_role user_role,
  action_type TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id UUID,
  old_values JSONB,
  new_values JSONB,
  is_late_entry BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE sync_conflicts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  table_name TEXT NOT NULL,
  record_id UUID NOT NULL,
  local_payload JSONB NOT NULL,
  server_payload JSONB NOT NULL,
  reported_by UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  status conflict_status NOT NULL DEFAULT 'pending',
  resolution_choice TEXT,
  resolved_by UUID REFERENCES profiles(id) ON DELETE SET NULL,
  resolved_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE backups (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  storage_path TEXT,
  status backup_status NOT NULL,
  size_bytes BIGINT,
  error_message TEXT,
  is_auto BOOLEAN NOT NULL DEFAULT false,
  expires_at TIMESTAMPTZ NOT NULL DEFAULT (now() + INTERVAL '1 month'),
  created_by UUID REFERENCES profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE app_settings (
  key TEXT PRIMARY KEY,
  value JSONB NOT NULL,
  updated_by UUID REFERENCES profiles(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE app_usage_weekly (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  week_start_date DATE NOT NULL UNIQUE,
  active_users_count INTEGER NOT NULL DEFAULT 0,
  total_sessions_count INTEGER NOT NULL DEFAULT 0,
  top_sections JSONB NOT NULL DEFAULT '[]'::jsonb,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 8. Performance Indexes
-- ----------------------------------------------------------------------------
CREATE INDEX idx_students_group_active ON students(group_id, is_active) WHERE deleted_at IS NULL;
CREATE INDEX idx_students_code ON students(student_code);
CREATE INDEX idx_students_name ON students(first_name, last_name);
CREATE INDEX idx_sessions_group_date ON sessions(group_id, session_date);
CREATE INDEX idx_attendance_session ON attendance(session_id);
CREATE INDEX idx_attendance_student_date ON attendance(student_id, recorded_at_device DESC);
CREATE INDEX idx_memorization_student ON memorization_records(student_id, page_number);
CREATE INDEX idx_memorization_session ON memorization_records(session_id);
CREATE INDEX idx_ratings_session ON student_ratings(session_id);
CREATE INDEX idx_ratings_student ON student_ratings(student_id);
CREATE INDEX idx_notes_student ON student_notes(student_id);
CREATE INDEX idx_announcements_expires ON announcements(expires_at);
CREATE INDEX idx_notifications_user_unread ON notifications(user_id, is_read, created_at DESC);
CREATE INDEX idx_activity_logs_created ON activity_logs(created_at DESC);
CREATE INDEX idx_sync_conflicts_status ON sync_conflicts(status);

-- Default app settings rows
INSERT INTO app_settings (key, value) VALUES
  ('maintenance_mode', '{"enabled": false, "message": "", "expected_return": null}'::jsonb),
  ('contact_links', '{"mosque_page_url": "", "mosque_label": "صفحة المسجد الرسمية", "developer_links": []}'::jsonb),
  ('seasonal_logo', '{"enabled": false, "logo_url": null, "start_date": null, "end_date": null}'::jsonb),
  ('app_release', '{"latest_version_code": 1, "latest_version_name": "1.0.0", "update_type": "optional", "apk_url": "", "sha256": "", "release_notes": ""}'::jsonb)
ON CONFLICT (key) DO NOTHING;
