import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const root = process.cwd();
const manifestPath = join(root, 'supabase', '.phase2111-fixture-manifest.json');
const runId = `phase2111_${Date.now().toString(36)}`;

function localEnv() {
  const output = execFileSync('supabase', ['status', '--output', 'env'], {
    cwd: root,
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  const values = {};
  for (const line of output.split(/\r?\n/)) {
    const index = line.indexOf('=');
    if (index > 0) values[line.slice(0, index)] = line.slice(index + 1).replace(/^"|"$/g, '');
  }
  const url = values.API_URL;
  if (!/^http:\/\/(127\.0\.0\.1|localhost):54321$/.test(url ?? '')) {
    throw new Error('Refusing non-local Supabase API URL');
  }
  return { url, key: values.SERVICE_ROLE_KEY };
}

const env = localEnv();
if (!env.key) throw new Error('Local service key was not provided by Supabase CLI');
const password = `P!${runId}_Strong9`;
const email = `${runId}@rawdat.local`;
const username = runId;
let userId = null;
const manifest = { runId, resources: [] };

function saveManifest() {
  mkdirSync(join(root, 'supabase'), { recursive: true });
  writeFileSync(manifestPath, JSON.stringify(manifest, null, 2));
}

async function api(path, options = {}) {
  const response = await fetch(`${env.url}${path}`, {
    ...options,
    headers: {
      apikey: env.key,
      Authorization: `Bearer ${env.key}`,
      'content-type': 'application/json',
      ...(options.headers ?? {}),
    },
  });
  const text = await response.text();
  let body = null;
  try { body = text ? JSON.parse(text) : null; } catch { body = { message: text.slice(0, 200) }; }
  return { status: response.status, body };
}

try {
  const created = await api('/auth/v1/admin/users', {
    method: 'POST',
    body: JSON.stringify({ email, password, email_confirm: true }),
  });
  if (created.status >= 300) throw new Error(`Auth creation failed (${created.status}): ${created.body?.code ?? 'unknown'} ${created.body?.message ?? ''}`);
  userId = created.body?.id ?? created.body?.user?.id;
  if (!userId) throw new Error('Auth creation returned no user id');
  manifest.resources.push({ type: 'auth_user', id: userId, status: 'created' });
  saveManifest();

  const profile = await api('/rest/v1/profiles', {
    method: 'POST',
    body: JSON.stringify({ id: userId, username, full_name: 'Phase 2.11.1 Probe', role: 'instructor', is_active: true, session_version: 1 }),
  });
  if (profile.status >= 300) throw new Error(`Profile creation failed (${profile.status}): ${profile.body?.code ?? 'unknown'} ${profile.body?.message ?? ''}`);
  manifest.resources.push({ type: 'profile', id: userId, status: 'created' });
  saveManifest();
  console.log('STAGE_A_B_VERIFIED');
} finally {
  if (userId) {
    const deleted = await api(`/auth/v1/admin/users/${userId}`, { method: 'DELETE' });
    manifest.resources.push({ type: 'auth_user', id: userId, cleanupStatus: deleted.status });
    saveManifest();
    const remaining = await api(`/rest/v1/profiles?id=eq.${userId}&select=id`);
    if (!Array.isArray(remaining.body) || remaining.body.length !== 0) {
      throw new Error('Profile cleanup verification failed');
    }
    console.log('ROLLBACK_VERIFIED');
  }
}
