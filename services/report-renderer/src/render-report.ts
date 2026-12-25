import { chromium, type Browser } from 'playwright';
import { type ReportModel } from './types.js';

const regularFont = new URL('../fonts/IBMPlexSansArabic-Regular.ttf', import.meta.url).pathname;
const boldFont = new URL('../fonts/IBMPlexSansArabic-Bold.ttf', import.meta.url).pathname;
const esc = (v: string) => v.replace(/[&<>'"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', "'": '&#39;', '"': '&quot;' }[c]!));
const pct = (v: number | null) => v === null ? '-' : `${(v * 100).toFixed(1)}%`;
const num = (v: number | null) => v === null ? '-' : v.toFixed(1);

export function buildHtml(model: ReportModel, regularPath = regularFont, boldPath = boldFont): string {
  const s = model.summary_data;
  const groups = s.groups.map((g) => `<tr><td>${esc(g.group_name)}</td><td>${g.total_students}</td><td>${pct(g.attendance_rate)}</td><td>${g.total_memorized_ayahs}</td></tr>`).join('');
  const students = s.students_by_progress.map((v, i) => `<tr><td>${i + 1}</td><td>${esc(v.student_name)}</td><td>${v.memorized_ayahs}</td><td>${pct(v.attendance_rate)}</td><td>${num(v.average_stars)}</td></tr>`).join('');
  return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><style>
  @font-face{font-family:IBMPlexArabic;src:url('file://${regularPath}')} @font-face{font-family:IBMPlexArabic;src:url('file://${boldPath}');font-weight:700}
  @page{size:A4;margin:16mm}*{box-sizing:border-box}body{font-family:IBMPlexArabic, sans-serif;color:#17212b;direction:rtl;text-align:right;font-size:11pt}h1{font-size:22pt;margin:0;color:#0d4b45}h2{font-size:15pt;border-bottom:2px solid #d9e6e2;padding-bottom:5px;margin-top:22px}.period{color:#53636b;margin:5px 0 18px}.cards{display:grid;grid-template-columns:repeat(3,1fr);gap:8px}.card{border:1px solid #d9e6e2;border-radius:8px;padding:9px;background:#f6faf9}.label{font-size:9pt;color:#53636b}.value{font-size:15pt;font-weight:700;color:#0d4b45}table{width:100%;border-collapse:collapse;margin-top:8px;direction:rtl;break-inside:auto}thead{display:table-header-group}th,td{border:1px solid #d9e6e2;padding:6px;text-align:right}th{background:#0d4b45;color:#fff}tr{break-inside:avoid}.footer{margin-top:25px;color:#69777c;font-size:9pt}
  </style></head><body><header><h1>${esc(model.school_name)}</h1><div class="period">التقرير الشهري للإحصائيات<br>الفترة: ${esc(model.period_start)} - ${esc(model.period_end)}</div></header>
  <section class="cards"><div class="card"><div class="label">إجمالي الطلبة</div><div class="value">${s.total_students}</div></div><div class="card"><div class="label">الطلبة النشطون</div><div class="value">${s.active_students}</div></div><div class="card"><div class="label">نسبة الحضور العامة</div><div class="value">${pct(s.overall_attendance_rate)}</div></div><div class="card"><div class="label">متوسط التقييم</div><div class="value">${num(s.overall_average_stars)} / 5</div></div><div class="card"><div class="label">مجموع الآيات المحفوظة</div><div class="value">${s.total_memorized_ayahs}</div></div></section>
  <h2>إحصائيات الأفواج</h2><table><thead><tr><th>الفوج</th><th>الطلبة</th><th>الحضور</th><th>الآيات المحفوظة</th></tr></thead><tbody>${groups || '<tr><td colspan="4">لا توجد بيانات أفواج في هذه الفترة.</td></tr>'}</tbody></table>
  <h2>ترتيب الطلبة حسب تقدم الحفظ</h2><table><thead><tr><th>الترتيب</th><th>الطالب</th><th>الآيات</th><th>الحضور</th><th>التقييم</th></tr></thead><tbody>${students || '<tr><td colspan="5">لا توجد بيانات طلبة في هذه الفترة.</td></tr>'}</tbody></table><div class="footer">تم إنشاء التقرير آليًا — رقم التقرير: ${esc(model.report_id)}</div></body></html>`;
}

export async function renderReport(model: ReportModel): Promise<Buffer> {
  let browser: Browser | undefined;
  try {
    browser = await chromium.launch({ headless: true });
    const page = await browser.newPage({ javaScriptEnabled: false });
    await page.setContent(buildHtml(model), { waitUntil: 'load' });
    await page.evaluate(() => document.fonts.ready);
    return await page.pdf({ format: 'A4', printBackground: true, preferCSSPageSize: true, displayHeaderFooter: false });
  } finally {
    await browser?.close();
  }
}
