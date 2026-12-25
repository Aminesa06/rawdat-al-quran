import { execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
const env = {}; for (const line of execFileSync('supabase', ['status', '--output', 'env'], { encoding: 'utf8' }).split(/\r?\n/)) { const p = line.split('=', 2); if (p.length === 2) env[p[0]] = p[1].replace(/^"|"$/g, ''); }
if (!/^http:\/\/(127\.0\.0\.1|localhost):54321$/.test(env.API_URL ?? '')) throw Error('non-local');
const runId = `phase2114_${Date.now().toString(36)}`, password = `P!${runId}_Strong9`, manifest = { runId, auth: [], profiles: [], requests: [] };
const base = env.API_URL;
async function request(url, options = {}) { const r = await fetch(base + url, { ...options, headers: { 'content-type': 'application/json', ...(options.headers ?? {}) } }); const t = await r.text(); let body; try { body = t ? JSON.parse(t) : null; } catch { body = { message: t.slice(0, 160) }; } return { status: r.status, body }; }
async function admin(url, options = {}) { return request(url, { ...options, headers: { apikey: env.SERVICE_ROLE_KEY, Authorization: `Bearer ${env.SERVICE_ROLE_KEY}`, ...(options.headers ?? {}) } }); }
async function login(email) { const r = await request('/auth/v1/token?grant_type=password', { method: 'POST', headers: { apikey: env.ANON_KEY }, body: JSON.stringify({ email, password }) }); return r.body?.access_token; }
async function fn(token, body) { return request('/functions/v1/manage-staff-account', { method: 'POST', headers: { Authorization: `Bearer ${token}` }, body: JSON.stringify(body) }); }
function save() { writeFileSync('supabase/.phase2114-manifest.json', JSON.stringify(manifest, null, 2)); }
const createdProfiles = new Set();
try {
  const tokens = [];
  for (const name of ['a', 'b']) {
    const email = `${runId}_${name}@rawdat.local`;
    const u = await admin('/auth/v1/admin/users', { method: 'POST', body: JSON.stringify({ email, password, email_confirm: true }) });
    const id = u.body?.id ?? u.body?.user?.id; if (!id) throw Error(`fixture auth failed ${u.status}`);
    manifest.auth.push({ id, name, status: 'created' }); save();
    const p = await admin('/rest/v1/profiles', { method: 'POST', body: JSON.stringify({ id, username: `${runId}_${name}`, full_name: `Phase 2.11.4 ${name}`, role: 'admin', is_active: true, session_version: 1 }) });
    if (p.status >= 300) throw Error(`fixture profile failed ${p.status}`); manifest.profiles.push({ id, name, status: 'created' }); save(); tokens.push(await login(email));
  }
  const key = `${runId}_same`, make = (token, username, fullName, k = key) => fn(token, { action: 'create', username, full_name: fullName, password, role: 'instructor', group_id: null, idempotency_key: k });
  const same = await Promise.all([make(tokens[0], `${runId}_same`, 'Same'), make(tokens[0], `${runId}_same`, 'Same')]);
  for (const r of same) if (r.body?.profile?.id) createdProfiles.add(r.body.profile.id);
  console.log(`SAME_CALLER ${same.map(r => `${r.status}:${r.body?.replayed ?? false}`).join(',')}`);
  const cross = await Promise.all([make(tokens[0], `${runId}_cross_a`, 'Cross A', `${runId}_cross`), make(tokens[1], `${runId}_cross_b`, 'Cross B', `${runId}_cross`)]);
  for (const r of cross) if (r.body?.profile?.id) createdProfiles.add(r.body.profile.id);
  console.log(`CROSS_CALLER ${cross.map(r => `${r.status}:${r.body?.replayed ?? false}`).join(',')}`);
  const extra = await fn(tokens[0], { action: 'update_instructor_name', instructor_id: manifest.auth[1].id, full_name: 'Nope', role: 'admin' }); console.log(`EXTRA_FIELDS ${extra.status}`);
  writeFileSync('supabase/.phase2114-results.json', JSON.stringify({ same: same.map(r => ({ status: r.status, replayed: r.body?.replayed })), cross: cross.map(r => ({ status: r.status, replayed: r.body?.replayed })), extra: extra.status }, null, 2));
} finally {
  for (const id of createdProfiles) await admin(`/auth/v1/admin/users/${id}`, { method: 'DELETE' });
  for (const x of manifest.auth) await admin(`/auth/v1/admin/users/${x.id}`, { method: 'DELETE' });
  execFileSync('docker', ['exec', 'supabase_db_rawdat_al_quran', 'psql', '-U', 'postgres', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-c', `DELETE FROM public.staff_account_requests WHERE idempotency_key LIKE '${runId}_%';`], { stdio: 'ignore' });
  save(); console.log('CLEANUP_ATTEMPTED');
}
