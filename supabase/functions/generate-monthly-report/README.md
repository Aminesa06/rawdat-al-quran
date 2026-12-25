# generate-monthly-report

تولّد هذه الوظيفة التقرير الشهري السابق، تبني PDF من `summary_data`، ترفعه إلى bucket الخاص `reports`، ثم تستدعي `finalize_auto_monthly_report`.

## الأسرار

يُضبط `SUPABASE_URL` و`SUPABASE_SERVICE_ROLE_KEY` و`REPORT_JOB_SECRET` داخل أسرار Supabase Edge Functions فقط. لا تُضاف إلى Flutter أو APK ولا تُطبع في السجلات. يجب أن يرسل المشغّل رأس `x-report-job-secret` المطابق للسر.

## النشر لاحقًا

```bash
supabase secrets set SUPABASE_URL="..." SUPABASE_SERVICE_ROLE_KEY="..." REPORT_JOB_SECRET="..."
supabase functions deploy generate-monthly-report
```

التشغيل الدوري عبر Cron أو Scheduler يحتاج إعدادًا سحابيًا منفصلًا، ولم يُنفذ محليًا.

## ملاحظة PDF العربي

تم تضمين IBM Plex Sans Arabic. `pdf-lib` يضمن تضمين الخط لكنه لا يطبق تشكيل الحروف العربية وإعادة ترتيب bidi مثل Flutter PDF بالكامل؛ يجب فحص PDF الناتج بصريًا قبل الإنتاج. إذا ظهر النص غير مشكّل، يلزم نقل التوليد إلى Renderer يدعم HarfBuzz (مثل خدمة PDF خارج Edge Function) دون تغيير مسار التقرير أو صلاحياته.
