import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const root = process.cwd();
const manifestPath = join(root, 'supabase', '.phase2112-fixture-manifest.json');
const resultPath = join(root, 'supabase', '.phase2112-runtime-results.json');
const runId = `phase2112_${Date.now().toString(36)}`;
const password = `P!${runId}_Strong9`;

function cliEnv() {
  const text = execFileSync('supabase', ['status', '--output', 'env'], { cwd: root, encoding: 'utf8' });
  const e = {};
  for (const line of text.split(/\r?\n/)) { const p = line.split('=', 2); if (p.length === 2) e[p[0]] = p[1].replace(/^"|"$/g, ''); }
  if (!/^http:\/\/(127\.0\.0\.1|localhost):54321$/.test(e.API_URL ?? '')) throw new Error('non-local API URL');
  return e;
}
const env = cliEnv();
const base = env.API_URL;
const manifest = { runId, resources: [] };
const results = [];
function save() { writeFileSync(manifestPath, JSON.stringify(manifest, null, 2)); }
function result(id, expected, actual, detail = '') { results.push({ id, expected, actual, detail }); }
async function req(url, options = {}) {
  const r = await fetch(base + url, { ...options, headers: { 'content-type': 'application/json', ...(options.headers ?? {}) } });
  const text = await r.text(); let body; try { body = text ? JSON.parse(text) : null; } catch { body = { message: text.slice(0, 200) }; }
  return { status: r.status, body };
}
async function adminReq(url, options = {}) { return req(url, { ...options, headers: { apikey: env.SERVICE_ROLE_KEY, Authorization: `Bearer ${env.SERVICE_ROLE_KEY}`, ...(options.headers ?? {}) } }); }
async function rest(method, table, body, query = '') { return adminReq(`/rest/v1/${table}${query}`, { method, headers: { Prefer: 'return=representation' }, body: body == null ? undefined : JSON.stringify(body) }); }
async function login(email) { const r = await req('/auth/v1/token?grant_type=password', { method: 'POST', headers: { apikey: env.ANON_KEY }, body: JSON.stringify({ email, password }) }); return r.body?.access_token; }
async function fn(token, body) { return req('/functions/v1/manage-staff-account', { method: 'POST', headers: { Authorization: `Bearer ${token}` }, body: JSON.stringify(body) }); }

const users = {};
try {
  const specs = [['admin','admin'],['main','main_supervisor'],['secA','secondary_supervisor'],['secB','secondary_supervisor'],['instA','instructor'],['instB','instructor']];
  for (const [name, role] of specs) {
    const email = `${runId}_${name}@rawdat.local`;
    const a = await adminReq('/auth/v1/admin/users', { method: 'POST', body: JSON.stringify({ email, password, email_confirm: true }) });
    if (a.status >= 300) throw new Error(`auth ${name} ${a.status} ${a.body?.code ?? ''}`);
    const id = a.body.id ?? a.body.user?.id; if (!id) throw new Error(`auth ${name} missing id`);
    users[name] = { id, email, role }; manifest.resources.push({ type: 'auth_user', name, id, status: 'created' }); save();
    const p = await rest('POST', 'profiles', { id, username: `${runId}_${name}`, full_name: `Phase 2.11.2 ${name}`, role, is_active: true, session_version: 1 });
    if (p.status >= 300) throw new Error(`profile ${name} ${p.status} ${p.body?.code ?? ''}`);
    manifest.resources.push({ type: 'profile', name, id, status: 'created' }); save();
  }
  const groups = {};
  for (const n of ['A','B']) { const g = await rest('POST', 'groups', { name: `${runId}_group_${n}`, gender: 'male', secondary_supervisor_id: users[`sec${n}`].id }); if (g.status >= 300) throw new Error(`group ${n} ${g.status}`); groups[n] = g.body[0] ?? g.body; manifest.resources.push({ type: 'group', name: n, id: groups[n].id, status: 'created' }); save(); }
  for (const n of ['A','B']) { const a = await rest('POST', 'group_instructors', { group_id: groups[n].id, instructor_id: users[`inst${n}`].id, role_type: 'primary' }); if (a.status >= 300) throw new Error(`assignment ${n} ${a.status}`); manifest.resources.push({ type: 'assignment', name: n, group_id: groups[n].id, instructor_id: users[`inst${n}`].id, status: 'created' }); save(); }
  for (const n of Object.keys(users)) users[n].token = await login(users[n].email);
  if (Object.values(users).some(x => !x.token)) throw new Error('fixture login failed');

  const noAuth = await req('/functions/v1/manage-staff-account', { method: 'POST', body: JSON.stringify({ action: 'create' }) }); result('AUTH-01', 401, noAuth.status, noAuth.body?.code ?? '');
  const bad = await req('/functions/v1/manage-staff-account', { method: 'POST', headers: { Authorization: 'Bearer invalid-phase2112' }, body: JSON.stringify({ action: 'create' }) }); result('AUTH-02', 401, bad.status, bad.body?.code ?? '');
  const make = (caller, name, role, group_id = null, key = `${runId}_${name}`) => fn(users[caller].token, { action: 'create', username: `${runId}_${name}`, full_name: `Created ${name}`, password, role, group_id, idempotency_key: key });
  for (const [id, caller, role, expected] of [['CREATE-ADMIN-INST','admin','instructor',201],['CREATE-MAIN-INST','main','instructor',201],['CREATE-ADMIN-SEC','admin','secondary_supervisor',201],['CREATE-MAIN-SEC','main','secondary_supervisor',201],['DENY-ADMIN-ADMIN','admin','admin',403],['DENY-MAIN-ADMIN','main','admin',403],['DENY-SEC-CREATE','secA','instructor',403],['DENY-INST-CREATE','instA','instructor',403]]) { const r = await make(caller, id.toLowerCase(), role, role === 'instructor' && expected === 201 ? null : null); result(id, expected, r.status, r.body?.error ?? r.body?.code ?? ''); }
  const idemKey = `${runId}_idem`; const first = await make('admin','idemfirst','instructor',null,idemKey); const replay = await make('admin','idemfirst','instructor',null,idemKey); result('IDEM-FIRST',201,first.status,first.body?.replayed ?? false); result('IDEM-REPLAY',200,replay.status,replay.body?.replayed ?? false);
  const mismatch = await fn(users.admin.token,{action:'create',username:`${runId}_idemdifferent`,full_name:'Different',password,role:'instructor',group_id:null,idempotency_key:idemKey}); result('IDEM-MISMATCH','REJECT',mismatch.status,mismatch.body?.replayed ?? '');
  const inScope = await fn(users.secA.token,{action:'update_instructor_name',instructor_id:users.instA.id,full_name:'Phase 2.11.2 Updated A'}); result('SEC-IN-SCOPE',200,inScope.status,inScope.body?.error ?? '');
  const outScope = await fn(users.secA.token,{action:'update_instructor_name',instructor_id:users.instB.id,full_name:'Should Not Change'}); result('SEC-OUT-SCOPE',403,outScope.status,outScope.body?.error ?? '');
  const protectedFields = await fn(users.secA.token,{action:'update_instructor_name',instructor_id:users.instA.id,full_name:'Allowed Name',role:'admin',username:'forged',is_active:false,session_version:99}); result('SEC-PROTECTED-FIELDS','REJECT_OR_NO_FIELD_CHANGE',protectedFields.status,'');
  writeFileSync(resultPath, JSON.stringify(results, null, 2)); console.log('PHASE2112_RUNTIME_COMPLETED');
} catch (e) { writeFileSync(resultPath, JSON.stringify({ error: String(e), results }, null, 2)); console.error('PHASE2112_RUNTIME_FAILED'); process.exitCode = 1; }
