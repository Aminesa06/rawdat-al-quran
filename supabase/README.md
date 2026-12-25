# إعداد قاعدة بيانات Supabase — مدرسة روضة القرآن

## 1. تطبيق الترحيلات (Migrations)
1. أنشئ مشروعاً جديداً على [Supabase](https://supabase.com) (أو اربط مشروعاً قائماً عبر `supabase link`).
2. نفّذ الملفات بالترتيب التالي من خلال **SQL Editor** أو عبر `supabase db push`:
   - `supabase/migrations/0001_initial_schema.sql`
   - `supabase/migrations/0002_rls_policies.sql`

## 2. ربط تطبيق Flutter (دون مفاتيح سرية)
مرّر متغيرات البيئة التالية عند التشغيل أو البناء:
```bash
flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```
> **تنبيه أمني:** يُمنع منعاً باتاً وضع `SUPABASE_SERVICE_ROLE_KEY` داخل كود Flutter.

## 3. ملاحظة مهمة حول النسخ الاحتياطي (Backup) وحدود خطة Supabase
- **الخطة المجانية (Free Tier):** لا تتضمن نسخاً احتياطياً آلياً من لوحة Supabase (`pg_dump` المدار من المنصة يتوفر في الخطط المدفوعة Pro فأعلى، كما لا تدعم Edge Functions تشغيل `pg_dump` ثنائياً بشكل مباشر).
- **نطاق لقطة JSON (ليست نسخة PostgreSQL كاملة):**
  - **ما تشمله اللقطة:** جميع جداول بيانات المدرسة في مخطط `public` (`profiles`, `groups`, `group_instructors`, `students`, `student_transfers`, `student_history`, `weekly_schedules`, `sessions`, `attendance`, `memorization_records`, `student_ratings`, `student_notes`, `announcements`, `documents`, `school_activities`, `activity_attendance`, `notifications`, `reports`, `activity_logs`, `sync_conflicts`, `app_settings`, `app_usage_weekly`).
  - **ما لا تشمله اللقطة:** جدول `auth.users` و`auth.identities` (كلمات المرور وجلسات المصادقة)، الملفات الثنائية في `storage.objects` (ملفات PDF والصور)، وإعدادات أدوار PostgreSQL والامتدادات والدوال.
- **آلية الاسترجاع والتحقق من السلامة:**
  - يتم الاسترجاع عبر Edge Function مخصصة للأدمن تقرأ ملف JSON، وتتحقق من تجزئة **SHA-256**، وتُدرج السجلات بترتيب يراعي القيود المرجعية (Foreign Keys) داخل معاملة واحدة (`BEGIN ... COMMIT`).
  - بعد الاسترجاع، يُتحقق من مطابقة عدد الصفوف لكل جدول مع البيانات الوصفية (`row_counts`) المسجلة في رأس ملف النسخة.
  - حجم بيانات المدرسة التقديري (~800 طالب، 10 أفواج، 30 مؤطراً) صغير جداً ويبقى ضمن حدود الخطة المجانية (500 MB قاعدة بيانات، 1 GB تخزين)، مع حذف النسخ الأقدم من شهر تلقائياً.
