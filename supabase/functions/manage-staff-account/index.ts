import { createClient, type SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2';
import {
  canCreateStaffAccount,
  canResetPassword,
  isActiveCallerProfile,
  isValidNewPassword,
  resetPasswordFailureCodes,
} from './policy.ts';

const supabaseUrl = Deno.env.get('SUPABASE_URL');
const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');

if (!supabaseUrl || !anonKey || !serviceRoleKey) {
  throw new Error('Required function configuration is missing');
}

const json = (body: Record<string, unknown>, status = 200, requestId: string) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      'Content-Type': 'application/json',
      'Cache-Control': 'no-store',
      'x-request-id': requestId,
    },
  });

const fail = (status: number, requestId: string) =>
  json({ error: status === 403 ? 'Forbidden' : 'Request rejected' }, status, requestId);

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

const asNonEmptyString = (value: unknown, maxLength: number) => {
  if (typeof value !== 'string') return null;
  const clean = value.trim();
  return clean.length > 0 && clean.length <= maxLength ? clean : null;
};

const createAdminClient = () => createClient(supabaseUrl!, serviceRoleKey!, {
  auth: { autoRefreshToken: false, persistSession: false },
});

const createCallerClient = (jwt: string) => createClient(supabaseUrl!, anonKey!, {
  auth: { autoRefreshToken: false, persistSession: false },
  global: { headers: { Authorization: `Bearer ${jwt}` } },
});

async function callerProfile(caller: SupabaseClient, userId: string) {
  const { data, error } = await caller
    .from('profiles')
    .select('id,role,is_active,username')
    .eq('id', userId)
    .maybeSingle();
  if (error || !isActiveCallerProfile(data)) return null;
  return data;
}

async function instructorInSecondaryScope(
  admin: SupabaseClient,
  secondaryId: string,
  instructorId: string,
) {
  const { data: groups, error: groupError } = await admin
    .from('groups')
    .select('id')
    .eq('secondary_supervisor_id', secondaryId);
  if (groupError || !groups || groups.length === 0) return false;
  const groupIds = groups.map((group) => group.id as string);
  const { data: assignment, error: assignmentError } = await admin
    .from('group_instructors')
    .select('group_id')
    .eq('instructor_id', instructorId)
    .in('group_id', groupIds)
    .limit(1)
    .maybeSingle();
  return !assignmentError && !!assignment;
}

async function createStaffAccount(
  admin: SupabaseClient,
  caller: { id: string; role: string },
  body: Record<string, unknown>,
  requestId: string,
) {
  if (caller.role !== 'admin' && caller.role !== 'main_supervisor') return fail(403, requestId);

  const username = asNonEmptyString(body.username, 64)?.toLowerCase();
  const fullName = asNonEmptyString(body.full_name, 160);
  const password = asNonEmptyString(body.password, 256);
  const requestedRole = asNonEmptyString(body.role, 40);
  const groupId = body.group_id === undefined || body.group_id === null
    ? null
    : asNonEmptyString(body.group_id, 80);
  const idempotencyKey = asNonEmptyString(body.idempotency_key, 160);

  if (!username || !/^[a-z0-9_]{3,64}$/.test(username) || !fullName ||
      !password || password.length < 8 || !requestedRole || !idempotencyKey) {
    return fail(400, requestId);
  }
  if (!canCreateStaffAccount(caller.role, requestedRole)) {
    return fail(403, requestId);
  }
  if (requestedRole === 'secondary_supervisor' && groupId) return fail(400, requestId);
  if (requestedRole === 'instructor' && groupId) {
    const { data: group, error: groupError } = await admin
      .from('groups')
      .select('id')
      .eq('id', groupId)
      .maybeSingle();
    if (groupError || !group) return fail(400, requestId);
  }

  const payloadHashBuffer = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(JSON.stringify({ username, fullName, requestedRole, groupId, password })),
  );
  const payloadHash = Array.from(new Uint8Array(payloadHashBuffer), (byte) => byte.toString(16).padStart(2, '0')).join('');

  const { data: requestRow, error: requestError } = await admin
    .from('staff_account_requests')
    .insert({ idempotency_key: idempotencyKey, created_by: caller.id, status: 'pending', payload_hash: payloadHash })
    .select('idempotency_key,status,auth_user_id')
    .maybeSingle();
  if (requestError) {
    const readPrevious = () => admin
      .from('staff_account_requests')
      .select('status,auth_user_id,created_by,payload_hash')
      .eq('idempotency_key', idempotencyKey)
      .eq('created_by', caller.id)
      .maybeSingle();
    let { data: previous } = await readPrevious();
    if (previous?.created_by === caller.id &&
        previous.payload_hash === payloadHash &&
        previous.status === 'completed' && previous.auth_user_id) {
      const { data: completed } = await admin
        .from('profiles')
        .select('id,username,full_name,role,is_active,session_version,updated_at')
        .eq('id', previous.auth_user_id)
        .maybeSingle();
      if (completed) return json({ profile: completed, replayed: true }, 200, requestId);
    }
    if (previous?.created_by === caller.id && previous?.payload_hash !== payloadHash) return fail(409, requestId);
    if (previous?.created_by === caller.id && previous.status === 'pending') {
      const delays = [100, 200, 400, 800, 1000];
      for (const delay of delays) {
        await new Promise((resolve) => setTimeout(resolve, delay));
        ({ data: previous } = await readPrevious());
        if (previous?.payload_hash !== payloadHash) return fail(409, requestId);
        if (previous?.status === 'completed' && previous.auth_user_id) {
          const { data: completed } = await admin
            .from('profiles')
            .select('id,username,full_name,role,is_active,session_version,updated_at')
            .eq('id', previous.auth_user_id)
            .maybeSingle();
          if (completed) return json({ profile: completed, replayed: true }, 200, requestId);
        }
        if (previous?.status === 'failed') return fail(409, requestId);
      }
      return json({ error: 'Request still in progress', code: 'IDEMPOTENCY_IN_PROGRESS' }, 202, requestId);
    }
    return fail(409, requestId);
  }
  if (!requestRow) return json({ error: 'Request rejected' }, 500, requestId);

  const { data: existingProfile, error: existingError } = await admin
    .from('profiles')
    .select('id')
    .eq('username', username)
    .maybeSingle();
  if (existingError) return json({ error: 'Request rejected' }, 500, requestId);
  if (existingProfile) {
    await admin.from('staff_account_requests').update({ status: 'failed' })
      .eq('idempotency_key', idempotencyKey).eq('created_by', caller.id);
    return fail(409, requestId);
  }

  const email = `${username}@rawdat.local`;
  let authUserId: string | null = null;
  try {
    const { data: authResult, error: authError } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
    });
    if (authError || !authResult.user) throw new Error('auth-create-failed');
    authUserId = authResult.user.id;

    const { data: profile, error: profileError } = await admin
      .from('profiles')
      .insert({
        id: authUserId,
        username,
        full_name: fullName,
        role: requestedRole,
        is_active: true,
        session_version: 1,
      })
      .select('id,username,full_name,role,is_active,session_version,updated_at')
      .single();
    if (profileError || !profile) throw new Error('profile-create-failed');

    if (groupId) {
      const { error: assignmentError } = await admin
        .from('group_instructors')
        .insert({ group_id: groupId, instructor_id: authUserId, role_type: 'primary' });
      if (assignmentError) throw new Error('assignment-create-failed');
    }

    const { error: completeError } = await admin
      .from('staff_account_requests')
      .update({ status: 'completed', auth_user_id: authUserId, completed_at: new Date().toISOString() })
      .eq('idempotency_key', idempotencyKey)
      .eq('created_by', caller.id);
    if (completeError) throw new Error('request-complete-failed');
    return json({ profile, replayed: false }, 201, requestId);
  } catch (_) {
    if (authUserId) {
      await admin.auth.admin.deleteUser(authUserId);
    }
    await admin
      .from('staff_account_requests')
      .update({ status: 'failed' })
      .eq('idempotency_key', idempotencyKey)
      .eq('created_by', caller.id);
    return json({ error: 'Account creation failed' }, 500, requestId);
  }
}

async function updateInstructorName(
  admin: SupabaseClient,
  caller: { id: string; role: string },
  body: Record<string, unknown>,
  requestId: string,
) {
  const instructorId = asNonEmptyString(body.instructor_id, 80);
  const fullName = asNonEmptyString(body.full_name, 160);
  if (!instructorId || !fullName) return fail(400, requestId);
  const allowedFields = new Set(['action', 'instructor_id', 'full_name']);
  if (Object.keys(body).some((key) => !allowedFields.has(key))) return fail(400, requestId);
  if (caller.role !== 'admin' && caller.role !== 'main_supervisor' && caller.role !== 'secondary_supervisor') {
    return fail(403, requestId);
  }

  const { data: target, error: targetError } = await admin
    .from('profiles')
    .select('id,role,is_active')
    .eq('id', instructorId)
    .maybeSingle();
  if (targetError || !target || target.role !== 'instructor' || target.is_active !== true) {
    return fail(404, requestId);
  }
  if (caller.role === 'secondary_supervisor' &&
      !(await instructorInSecondaryScope(admin, caller.id, instructorId))) {
    return fail(403, requestId);
  }

  const { data: updated, error } = await admin
    .from('profiles')
    .update({ full_name: fullName })
    .eq('id', instructorId)
    .select('id,username,full_name,role,is_active,session_version,updated_at')
    .single();
  if (error || !updated) return json({ error: 'Update failed' }, 500, requestId);
  return json({ profile: updated }, 200, requestId);
}

async function resetStaffPassword(
  admin: SupabaseClient,
  caller: { id: string; role: string },
  body: Record<string, unknown>,
  requestId: string,
) {
  const targetId = asNonEmptyString(body.target_id, 80);
  const newPassword = typeof body.new_password === 'string'
    ? body.new_password
    : null;
  if (!targetId || !isValidNewPassword(newPassword)) {
    return fail(400, requestId);
  }

  const { data: target, error: targetError } = await admin
    .from('profiles')
    .select('id,role,is_active,session_version')
    .eq('id', targetId)
    .maybeSingle();
  if (targetError || !target) return fail(404, requestId);
  if (!canResetPassword(caller.role, target.role as string, caller.id, target.id as string)) {
    return fail(403, requestId);
  }

  const { error: passwordError } = await admin.auth.admin.updateUserById(
    target.id as string,
    { password: newPassword },
  );
  if (passwordError) return json({ error: 'Password reset failed' }, 500, requestId);

  const currentVersion = Number(target.session_version);
  if (!Number.isInteger(currentVersion) || currentVersion < 1) {
    return json({
      error: 'Password changed, but session invalidation could not be completed',
      code: resetPasswordFailureCodes.invalidVersion,
    }, 500, requestId);
  }

  const { data: updated, error: profileError } = await admin
    .from('profiles')
    .update({ session_version: currentVersion + 1 })
    .eq('id', target.id as string)
    .eq('session_version', currentVersion)
    .select('id,username,full_name,role,is_active,session_version,updated_at')
    .maybeSingle();
  if (profileError || !updated) {
    return json({
      error: 'Password changed, but session invalidation could not be completed',
      code: resetPasswordFailureCodes.profileVersionUpdate,
    }, 500, requestId);
  }

  const { error: revokeError } = await admin.rpc('revoke_staff_auth_sessions', {
    p_user_id: target.id,
  });
  if (revokeError) {
    return json({
      error: 'Password changed, but session invalidation could not be completed',
      code: resetPasswordFailureCodes.sessionRevocation,
    }, 500, requestId);
  }

  return json({ profile: updated }, 200, requestId);
}

Deno.serve(async (request) => {
  const requestId = crypto.randomUUID();
  if (request.method !== 'POST') return fail(405, requestId);
  const authorization = request.headers.get('authorization') ?? '';
  const match = authorization.match(/^Bearer\s+(.+)$/i);
  if (!match) return fail(401, requestId);

  try {
    const callerClient = createCallerClient(match[1]);
    const { data: userData, error: userError } = await callerClient.auth.getUser(match[1]);
    if (userError || !userData.user) return fail(401, requestId);
    const profile = await callerProfile(callerClient, userData.user.id);
    if (!profile) return fail(403, requestId);
    const body = await request.json();
    if (!isRecord(body) || typeof body.action !== 'string') return fail(400, requestId);
    const admin = createAdminClient();
    if (body.action === 'create') return await createStaffAccount(admin, profile, body, requestId);
    if (body.action === 'update_instructor_name') {
      return await updateInstructorName(admin, profile, body, requestId);
    }
    if (body.action === 'reset_password') {
      return await resetStaffPassword(admin, profile, body, requestId);
    }
    return fail(400, requestId);
  } catch (_) {
    console.error('manage-staff-account failed', { request_id: requestId });
    return json({ error: 'Request failed' }, 500, requestId);
  }
});
