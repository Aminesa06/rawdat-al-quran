import { execFileSync } from 'node:child_process';
const e = {}; for (const l of execFileSync('supabase', ['status', '--output', 'env'], { encoding: 'utf8' }).split(/\r?\n/)) { const p = l.split('=', 2); if (p.length === 2) e[p[0]] = p[1].replace(/^"|"$/g, ''); }
const base = e.API_URL, key = e.SERVICE_ROLE_KEY, anon = e.ANON_KEY, mode = process.argv[2];
if (!/^http:\/\/(127\.0\.0\.1|localhost):54321$/.test(base) || !mode) throw Error('invalid local test setup');
const run = `phase2115fail_${mode}_${Date.now().toString(36)}`, password = `P!${run}_Strong9`;
async function q(url, options = {}) { const r = await fetch(base + url, { ...options, headers: { 'content-type': 'application/json', ...(options.headers ?? {}) } }); const t = await r.text(); let body; try { body = t ? JSON.parse(t) : null; } catch { body = {}; } return { status: r.status, body }; }
async function admin(url, options = {}) { return q(url, { ...options, headers: { apikey: key, Authorization: `Bearer ${key}`, ...(options.headers ?? {}) } }); }
let callerId;
try {
  const u = await admin('/auth/v1/admin/users', { method: 'POST', body: JSON.stringify({ email: `${run}@rawdat.local`, password, email_confirm: true }) });
  callerId = u.body.id ?? u.body.user?.id;
  await admin('/rest/v1/profiles', { method: 'POST', body: JSON.stringify({ id: callerId, username: run, full_name: run, role: 'admin', is_active: true, session_version: 1 }) });
  const token = (await q('/auth/v1/token?grant_type=password', { method: 'POST', headers: { apikey: anon }, body: JSON.stringify({ email: `${run}@rawdat.local`, password }) })).body.access_token;
  const response = await q('/functions/v1/manage-staff-account', { method: 'POST', headers: { Authorization: `Bearer ${token}` }, body: JSON.stringify({ action: 'create', username: `${run}_target`, full_name: 'Failure Target', password, role: 'instructor', group_id: null, idempotency_key: `${run}_key` }) });
  console.log(`FAILURE_${mode} ${response.status}`);
} finally {
  const listed = await admin('/auth/v1/admin/users?per_page=100');
  for (const user of (listed.body?.users ?? []).filter((x) => x.email?.startsWith(`${run}_`) || x.email === `${run}@rawdat.local`)) {
    await admin(`/auth/v1/admin/users/${user.id}`, { method: 'DELETE' });
  }
  execFileSync('docker', ['exec', 'supabase_db_rawdat_al_quran', 'psql', '-U', 'postgres', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-c', `DELETE FROM public.staff_account_requests WHERE idempotency_key LIKE '${run}_%';`], { stdio: 'ignore' });
}
