const supabaseUrl = Deno.env.get('SUPABASE_URL');
const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
const jobSecret = Deno.env.get('REPORT_JOB_SECRET');
const rendererUrl = Deno.env.get('REPORT_RENDERER_URL');
const rendererSecret = Deno.env.get('REPORT_RENDERER_SECRET');
const MAX_PDF_BYTES = 10 * 1024 * 1024;
if (!supabaseUrl || !serviceRoleKey || !jobSecret || !rendererUrl || !rendererSecret) throw new Error('Required report configuration is missing');
const headers = { apikey: serviceRoleKey, Authorization: `Bearer ${serviceRoleKey}`, 'Content-Type': 'application/json' };
const json = (body: unknown, status = 200, id?: string) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', ...(id ? { 'x-request-id': id } : {}) } });
const hmac = async (secret: string, value: string) => { const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']); return [...new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(value)))].map((v) => v.toString(16).padStart(2, '0')).join(''); };
const fixedEqual = (a: string, b: string) => { const aa = new TextEncoder().encode(a); const bb = new TextEncoder().encode(b); let diff = aa.length ^ bb.length; for (let i = 0; i < Math.max(aa.length, bb.length); i++) diff |= (aa[i % Math.max(aa.length, 1)] ?? 0) ^ (bb[i % Math.max(bb.length, 1)] ?? 0); return diff === 0; };
const text = (v: unknown, fallback = '-') => v === null || v === undefined || v === '' ? fallback : String(v);
const isPdf = (bytes: Uint8Array) => bytes.length >= 5 && new TextDecoder().decode(bytes.slice(0, 4)) === '%PDF';

async function storageStatus(path: string): Promise<'valid' | 'missing' | 'invalid'> {
  const response = await fetch(`${supabaseUrl}/storage/v1/object/reports/${path}`, { headers });
  if (response.status === 404) return 'missing';
  if (!response.ok) return 'invalid';
  const type = response.headers.get('content-type')?.split(';')[0].toLowerCase();
  const bytes = new Uint8Array(await response.arrayBuffer());
  return type === 'application/pdf' && bytes.length > 0 && bytes.length <= MAX_PDF_BYTES && isPdf(bytes) ? 'valid' : 'invalid';
}

function reportModel(report: Record<string, unknown>) {
  const s = report.summary_data && typeof report.summary_data === 'object' ? report.summary_data as Record<string, unknown> : {};
  const n = (v: unknown) => typeof v === 'number' && Number.isFinite(v) ? v : 0;
  const nn = (v: unknown) => v === null || v === undefined ? null : n(v);
  const arr = (v: unknown) => Array.isArray(v) ? v : [];
  return { report_id: String(report.id), school_name: 'مدرسة روضة القرآن', period_start: String(report.period_start), period_end: String(report.period_end), summary_data: {
    total_students: n(s.total_students), active_students: n(s.active_students), overall_attendance_rate: nn(s.overall_attendance_rate), overall_average_stars: nn(s.overall_average_stars), total_memorized_ayahs: n(s.total_memorized_ayahs),
    groups: arr(s.groups).map((v) => { const g = v as Record<string, unknown>; return { group_name: text(g.group_name), total_students: n(g.total_students), attendance_rate: nn(g.attendance_rate), total_memorized_ayahs: n(g.total_memorized_ayahs) }; }),
    students_by_progress: arr(s.students_by_progress).map((v) => { const st = v as Record<string, unknown>; return { student_name: text(st.student_name), memorized_ayahs: n(st.memorized_ayahs), attendance_rate: nn(st.attendance_rate), average_stars: nn(st.average_stars) }; }),
  } };
}

Deno.serve(async (request) => {
  const id = crypto.randomUUID();
  if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405, id);
  if (!fixedEqual(request.headers.get('x-report-job-secret') ?? '', jobSecret)) return json({ error: 'Unauthorized' }, 401, id);
  try {
    const generated = await fetch(`${supabaseUrl}/rest/v1/rpc/generate_auto_monthly_report`, { method: 'POST', headers, body: '{}' });
    if (!generated.ok) throw new Error(`generate:${generated.status}`);
    const reportId = await generated.json() as string;
    if (!reportId) throw new Error('generate:empty');
    const response = await fetch(`${supabaseUrl}/rest/v1/reports?id=eq.${encodeURIComponent(reportId)}&select=id,report_type,is_auto,group_id,period_start,period_end,storage_path,summary_data`, { headers });
    if (!response.ok) throw new Error(`lookup:${response.status}`);
    const rows = await response.json() as Array<Record<string, unknown>>; const report = rows[0];
    if (!report || report.report_type !== 'monthly' || report.is_auto !== true || report.group_id !== null) throw new Error('lookup:invalid-report');
    const path = `monthly/auto/${report.period_start}_${report.period_end}.pdf`;
    if (report.storage_path && report.storage_path === path && await storageStatus(path) === 'valid') return json({ report_id: report.id, storage_path: path, reused: true }, 200, id);
    const body = JSON.stringify(reportModel(report)); const timestamp = String(Math.floor(Date.now() / 1000)); const signature = await hmac(rendererSecret, `${timestamp}.${body}`);
    const rendered = await fetch(`${rendererUrl.replace(/\/$/, '')}/render`, { method: 'POST', headers: { 'Content-Type': 'application/json', 'x-report-timestamp': timestamp, 'x-report-signature': signature }, body });
    if (!rendered.ok) throw new Error(`renderer:${rendered.status}`);
    const pdf = new Uint8Array(await rendered.arrayBuffer()); if (pdf.length > MAX_PDF_BYTES || !isPdf(pdf)) throw new Error('renderer:invalid-pdf');
    const upload = await fetch(`${supabaseUrl}/storage/v1/object/reports/${path}`, { method: 'POST', headers: { ...headers, 'x-upsert': 'true', 'Content-Type': 'application/pdf' }, body: pdf });
    if (!upload.ok) throw new Error(`upload:${upload.status}`);
    const finalize = await fetch(`${supabaseUrl}/rest/v1/rpc/finalize_auto_monthly_report`, { method: 'POST', headers, body: JSON.stringify({ p_report_id: report.id, p_storage_path: path }) });
    if (!finalize.ok) throw new Error(`finalize:${finalize.status}`);
    if (await storageStatus(path) !== 'valid') throw new Error('verify:storage');
    return json({ report_id: report.id, storage_path: path, reused: false }, 200, id);
  } catch (error) {
    console.error('monthly-report failed', { request_id: id, stage: error instanceof Error ? error.message.split(':')[0] : 'unknown' });
    return json({ error: 'Monthly report generation failed', request_id: id }, 500, id);
  }
});
