# Cleanup Audit — `57b86b57c8634c30a3f475f770f7a958`

الحالة: **قراءة ساكنة فقط**. لم تُنفذ أي عملية حذف أو تعديل أو تسجيل دخول أو اختبار أو Migration.

## 1. الـManifest

الملفات المحلية التي تحتوي هذا `run_id`:

- `supabase/tests/storage_test_fixture_state_v2.json`
- `supabase/tests/storage_security_run_manifest.json`
- `supabase/tests/storage_security_run_manifest.json.pre_orphan_20261223.bak`
- `supabase/tests/storage_security_run_manifest.backup-20261223-151945.json`
- `supabase/tests/storage_security_run_manifest.backup-20261223-152414.json`
- `supabase/tests/storage_security_run_manifest.1d76ca3f.json`

`storage_test_fixture_state_v2.json` يحتوي:

`version`, `marker`, `users`, `profiles`, `groups`, `assignments`, `run_id`.

الـManifest الأساسي يحتوي:

`version`, `fixture_marker`, `run_id`, `users`, `groups`, `assignments`, `objects`, `report_paths`, `report_probe`.

ملخص الـManifest الأساسي:

- `fixture_marker`: `rawdat-storage-security-fixture-v2`
- Auth users: 5
- Profiles: 5
- Groups: 2
- Instructor assignments: 1
- Storage objects: 60، منها 54 `created` و6 `deleted`
- Report paths: 54
- Bucket حسب نمط المسار: 57 في `reports` و3 في `admin_documents`
- `report_probe.orphan_path` موجود ومسجل، وحالته في الـManifest `created`.

المعرّفات المسجلة:

- Users: `a0215466-a113-4bd2-802c-7f7da550180b`, `0b2c8c33-e30e-467e-9dce-8a9f2c562d2a`, `dda0dd7c-0a12-4c82-930d-62b4237d091b`, `a2b98820-c8bc-4ea7-81cb-e7cabd545a88`, `7853380f-d61a-444c-9e5b-c63993da5325`.
- Groups: `2c4ef050-c60e-4553-975c-64e5971728d2`, `7864f5bb-eca0-4fc7-bf55-41a50a231ef7`.
- Assignment: المجموعة الأولى مع المؤطر `a2b98820-c8bc-4ea7-81cb-e7cabd545a88`، والدور `primary`.

لا تحتوي هذه الملفات على JWT أو كلمات مرور أو مفاتيح. لم أعرض عناوين البريد كاملة.

يوجد أيضًا ملفان مستقلان لحساب Admin الخاص بـprobe، ولا يحملان `run_id` الرئيسي:

- `supabase/tests/report_delete_probe_admin_fixture_manifest.json`: Auth ID يبدأ بـ`e6a7c1ef`، والغرض `report_delete_authorization_probe_admin`.
- `supabase/tests/report_delete_probe_admin_fixture_manifest_v2.json`: Auth ID يبدأ بـ`eacbfe21`، والغرض نفسه.

كلاهما يسجل `auth_status=created` و`profile_status=created` و`jwt_status=verified_in_process_only` حسب الملف؛ وجودهما الفعلي في Auth لم يُتحقق منه.

## 2. سكربتات اختبار التخزين

اللغة الأساسية: PowerShell، مع SQL وJavaScript مساعدَين.

- `supabase/tests/prepare_storage_test_fixtures.ps1`: ينشئ/يتحقق من Auth users وProfiles وGroups وAssignment، ثم يسجل الدخول محليًا ويضع التوكنات في متغيرات البيئة.
- `supabase/tests/storage_security_test.ps1`: اختبار Storage السلوكي؛ يستخدم `Invoke-WebRequest` مع Local API، وينفذ POST/GET/DELETE عند تشغيله.
- `supabase/tests/run_report_delete_authorization_probe.ps1`: جسر SQL يستخدم Docker و`psql` محليًا.
- `supabase/tests/report_delete_authorization_probe_test.sql`: اختبار SQL للتفويض.
- `supabase/storage-runtime/verify-runtime.ps1`: فحوص Runtime إضافية.
- `supabase/storage-runtime/pg.js` و`object.js`: أدوات JavaScript لـRuntime.
- `supabase/tests/inspect_storage_fixtures_readonly.ps1`: فاحص القراءة فقط الذي أُنشئ سابقًا؛ لا ينشئ جلسات ولا يستدعي اختبار Storage.
- `supabase/tests/cleanup_storage_test_fixtures.ps1`: سكربت تنظيف سابق، يستخدم Storage API وLocal Auth Admin API، ولم يُشغّل.

طريقة إنشاء العميل:

- PowerShell: `Invoke-WebRequest` أو `Invoke-RestMethod` إلى `http://127.0.0.1:54321`.
- JavaScript: غير متحقق من تنفيذه في هذه المهمة.
- متغيرات البيئة التي تقرأها السكربتات تشمل أسماء مثل `SUPABASE_LOCAL_URL`, `SUPABASE_LOCAL_PUBLISHABLE_KEY`, `SUPABASE_LOCAL_SECRET_KEY`, ومتغيرات توكنات الأدوار؛ لم تُطبع قيمها.

## 3. مقارنة `public.reports`

الـManifest يسجل `storage_path` فقط ولا يسجل معرفات صفوف `reports` أو `generated_by` أو `group_id` لكل صف.

لم تُنفذ قراءة قاعدة البيانات المحلية في هذه المهمة؛ لذلك النتيجة الفعلية للمقارنة هي:

| المجموعة | النتيجة |
|---|---|
| المطابق | غير موجود — لم تُقرأ القاعدة |
| موجود في القاعدة فقط | غير موجود — لم تُقرأ القاعدة |
| موجود في الـManifest فقط | غير موجود — لا يمكن إثباته دون قراءة القاعدة |

الاستعلام القراءة-فقط المطلوب للتحقق لاحقًا هو:

```sql
BEGIN TRANSACTION READ ONLY;
SELECT id, generated_by, group_id, storage_path
FROM public.reports
WHERE generated_by IN (
  'a0215466-a113-4bd2-802c-7f7da550180b',
  '0b2c8c33-e30e-467e-9dce-8a9f2c562d2a',
  'dda0dd7c-0a12-4c82-930d-62b4237d091b',
  'a2b98820-c8bc-4ea7-81cb-e7cabd545a88',
  '7853380f-d61a-444c-9e5b-c63993da5325'
)
OR group_id IN (
  '2c4ef050-c60e-4553-975c-64e5971728d2',
  '7864f5bb-eca0-4fc7-bf55-41a50a231ef7'
);
ROLLBACK;
```

لم يُنفذ هذا الاستعلام.

## 4. مقارنة `storage.objects`

الـManifest يسجل مسارات Objects، لكن وجودها الفعلي في `storage.objects` والملف الفعلي عبر Storage API غير مثبت في هذه المهمة.

| المجموعة | النتيجة |
|---|---|
| المطابق | غير موجود — لم تُقرأ `storage.objects` |
| موجود في القاعدة فقط | غير موجود — لم تُقرأ القاعدة |
| موجود في الـManifest فقط | غير موجود — لا يمكن إثباته دون القراءة |

الـOrphan المسجل هو:

`reports/custom/2c4ef050-c60e-4553-975c-64e5971728d2/report-delete-probe-orphan-57b86b57c8634c30a3f475f770f7a958-81ef8edad705467e9bed6c9505cbbb82.pdf`

حالته المسجلة `created`، لكن وجوده الفعلي: **غير موجود — غير متحقق**.

## 5. حسابا Admin الخاصان بالـprobe

نعم، كلاهما مسجل في Manifest مستقل:

- `e6a7c1ef-4d73-4e7a-b877-046d95af380e`: أنشأه `supabase/tests/create_report_delete_probe_admin.ps1`، في `report_delete_probe_admin_fixture_manifest.json`.
- `eacbfe21-f61f-45ac-ace6-2092a0bb8cd7`: أنشأه السكربت نفسه، في `report_delete_probe_admin_fixture_manifest_v2.json`.

لا يوجد دليل Runtime في هذه المهمة على بقاء الحسابين أو الـProfiles.

## 6. Triggers

من تعريفات Migrations المحلية، تم العثور على Triggers غير داخلية على:

- `profiles`: `trg_profiles_updated_at`، `BEFORE UPDATE`، يستدعي `set_updated_at()` ويكتب `updated_at` عند التحديث.
- `groups`: `trg_groups_updated_at`، `BEFORE UPDATE`، يستدعي `set_updated_at()` ويكتب `updated_at` عند التحديث.

لم تُثبت Triggers غير داخلية على:

- `auth.users`: غير موجود في تعريفات Migrations المفحوصة.
- `group_instructors`: غير موجود.
- `reports`: غير موجود.
- `storage.objects`: غير موجود.

هذه نتيجة فحص ملفات Migrations فقط، وليست قراءة من `pg_trigger` في قاعدة البيانات المحلية.

لا يظهر أي Trigger مفحوص يمنع DELETE أو ينشئ صفوفًا جديدة عند DELETE/INSERT. Triggers `updated_at` تعمل عند UPDATE فقط.

## 7. حذف Admin للتقرير في التطبيق

لا يوجد مسار Flutter فعلي لحذف تقرير محفوظ من `public.reports` في الكود المفحوص.

الموجود هو:

- أرشفة التقرير في `lib/features/reports/data/supabase_reports_repository.dart:451` وما بعدها.
- رفع ملف التقرير في Storage ثم إدخال سجل `reports` في السطر 521 تقريبًا.
- حذف ملف Storage فقط كتعويض عند فشل إدخال سجل التقرير في `_cleanupUploadedFile`، عند السطر 570 وما بعده؛ هذا ليس حذف تقرير ناجحًا من واجهة المستخدم.
- شاشة التقارير تستدعي الأرشفة في `lib/features/reports/presentation/reports_screen.dart:123`، وتعرض التنزيل فقط للتقارير المحفوظة.

لذلك لا يمكن القول إن Admin يحذف الملف وسجل `reports` معًا؛ مسار حذف التقرير الكامل **غير موجود** في التطبيق الحالي. وسياسة Storage DELETE وحدها لا تثبت وجود مسار Flutter للحذف.

## الأوامر والفحوص المستخدمة

استُخدمت فحوص قراءة محلية فقط:

```powershell
rg --files supabase/tests
rg -n "CREATE TRIGGER|DROP TRIGGER" supabase/migrations -g '*.sql'
rg -n -i "delete|remove|archive|أرشفة|حذف" lib/features/reports -g '*.dart'
Get-Content ... | ConvertFrom-Json
```

لم تُنفذ أوامر `supabase`, `docker`, `psql`, SQL، Storage API، Auth API، أو سكربتات الاختبار والتنظيف في هذه المهمة.

## الخلاصة

- البيئة المحلية الفعلية: **غير متحقق** في هذه المهمة.
- ملكية ووجود Objects: **غير متحقق**.
- مقارنة Reports: **غير متحقق**.
- الحسابان الإضافيان: مسجلان في Manifests مستقلة، والوجود الفعلي **غير متحقق**.
- Triggers: نتيجة ساكنة من Migrations فقط.
- قرار التنظيف: **ممنوع حاليًا** حتى تُنفذ قراءة محلية مستقلة وتُحسم كل حالات الوجود والملكية.
