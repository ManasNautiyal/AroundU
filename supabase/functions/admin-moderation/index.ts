// AroundU Privileged Admin Moderation Edge Function
// Enforces Auth-layer user bans, session revocation, and audit logging.
// Deploy with: supabase functions deploy admin-moderation
// Optional production CORS restriction (comma-separated origins, once deployed to a domain/host):
//   supabase secrets set ALLOWED_ORIGINS=https://your-hosted-web-origin
// When ALLOWED_ORIGINS is set, set ALLOW_LOCALHOST_CORS=true only for local web testing.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function resolveCorsHeaders(req: Request): Record<string, string> {
  const origin = (req.headers.get('Origin') ?? '').trim();
  const configuredRaw = (Deno.env.get('ALLOWED_ORIGINS') ?? '').trim();
  const allowLocalCors =
    (Deno.env.get('ALLOW_LOCALHOST_CORS') ?? '').trim().toLowerCase() === 'true';
  const allowedList = configuredRaw
    .split(',')
    .map((s) => s.trim().toLowerCase())
    .filter(Boolean);

  let allowOrigin = '';
  if (origin) {
    const originLower = origin.toLowerCase();
    const isLocalOrigin =
      originLower.startsWith('http://localhost:') ||
      originLower === 'http://localhost' ||
      originLower.startsWith('http://127.0.0.1:') ||
      originLower === 'http://127.0.0.1';

    if (allowedList.length > 0) {
      if (allowedList.includes(originLower) || (allowLocalCors && isLocalOrigin)) {
        allowOrigin = origin;
      }
    } else if (isLocalOrigin) {
      // Pre-domain / local Web testing mode before ALLOWED_ORIGINS is configured.
      allowOrigin = origin;
    }
  }

  return {
    ...(allowOrigin ? { 'Access-Control-Allow-Origin': allowOrigin } : {}),
    'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Vary': 'Origin',
    'X-Content-Type-Options': 'nosniff',
  };
}

function jsonResponse(req: Request, payload: unknown, status = 200): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...resolveCorsHeaders(req), 'content-type': 'application/json' },
  });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: resolveCorsHeaders(req) });
  }
  if (req.method !== 'POST') {
    return jsonResponse(req, { error: 'Method not allowed' }, 405);
  }

  try {
    const authHeader = req.headers.get('Authorization') ?? '';
    const token = authHeader.replace(/^Bearer\s+/i, '').trim();
    if (!token) {
      return jsonResponse(req, { error: 'Missing Authorization header' }, 401);
    }

    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const supabaseAnonKey =
      Deno.env.get('SUPABASE_ANON_KEY') ?? req.headers.get('apikey') ?? '';
    const serviceRoleKey = (Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '').trim();

    if (!supabaseUrl || !supabaseAnonKey || !serviceRoleKey) {
      return jsonResponse(req, { error: 'Server environment misconfigured' }, 500);
    }

    const userClient = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
    });

    const { data: authData, error: authError } = await userClient.auth.getUser(token);
    if (authError || !authData.user) {
      return jsonResponse(req, { error: 'Unauthorized' }, 401);
    }

    const { data: isAdmin, error: adminErr } = await userClient.rpc('is_admin_user');
    if (adminErr || isAdmin !== true) {
      return jsonResponse(req, { error: 'Forbidden' }, 403);
    }

    let body: Record<string, unknown>;
    try {
      const parsed = await req.json();
      if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
        return jsonResponse(req, { error: 'Invalid JSON payload' }, 400);
      }
      body = parsed as Record<string, unknown>;
    } catch {
      return jsonResponse(req, { error: 'Invalid JSON payload' }, 400);
    }

    const action = String(body.action ?? '').trim();
    const adminId = authData.user.id;
    const adminClient = createClient(supabaseUrl, serviceRoleKey);

    if (action === 'set_ban_status') {
      const targetUserId = String(body.targetUserId ?? '').trim();
      const isBanned = body.isBanned === true;
      if (!UUID_REGEX.test(targetUserId)) {
        return jsonResponse(req, { error: 'Invalid targetUserId' }, 400);
      }
      if (targetUserId === adminId) {
        return jsonResponse(req, { error: 'Admins cannot ban themselves' }, 400);
      }

      const { data: existingRow, error: fetchErr } = await adminClient
        .from('users')
        .select('name, email, is_deleted, is_admin, is_banned')
        .eq('id', targetUserId)
        .maybeSingle();
      if (fetchErr || !existingRow) {
        return jsonResponse(req, { error: 'Target user not found' }, 404);
      }
      if (existingRow.is_admin === true) {
        return jsonResponse(req, { error: 'Cannot alter ban status of another admin' }, 403);
      }

      const updatePayload: Record<string, unknown> = {
        is_banned: isBanned,
        is_ghost_mode: isBanned,
        ...(isBanned ? { location: null } : {}),
        updated_at: new Date().toISOString(),
      };

      // Repair accounts that were previously flagged is_deleted=true by older
      // ban logic while never reactivating genuinely scrubbed accounts.
      if (!isBanned) {
        const existingEmail = String(existingRow?.email ?? '').toLowerCase();
        const existingName = String(existingRow?.name ?? '');
        if (
          existingRow?.is_deleted === true &&
          existingName !== 'Deleted User' &&
          !existingEmail.endsWith('@aroundu.local')
        ) {
          updatePayload.is_deleted = false;
        }
      }

      // Ban/unban at Supabase Auth level first so DB/Auth do not diverge silently.
      const prevBanDuration = existingRow.is_banned === true ? '876000h' : 'none';
      const { error: authBanErr } = await adminClient.auth.admin.updateUserById(targetUserId, {
        ban_duration: isBanned ? '876000h' : 'none',
      });
      if (authBanErr) {
        console.error('[admin-moderation] Auth ban update failed:', authBanErr);
        return jsonResponse(req, { error: 'Auth ban update failed' }, 500);
      }

      const { error: dbErr } = await adminClient
        .from('users')
        .update(updatePayload)
        .eq('id', targetUserId);
      if (dbErr) {
        // Compensate Auth ban change so Auth and DB stay consistent.
        try {
          await adminClient.auth.admin.updateUserById(targetUserId, {
            ban_duration: prevBanDuration,
          });
        } catch (_) {}
        return jsonResponse(req, { error: 'Database update failed' }, 500);
      }

      if (isBanned) {
        try {
          await adminClient.auth.admin.signOut(targetUserId, 'global');
        } catch (signOutErr) {
          console.error('[admin-moderation] Global signOut warning:', signOutErr);
        }
      }

      const { error: auditErr } = await adminClient.from('admin_audit_logs').insert({
        admin_id: adminId,
        action: isBanned ? 'ban_user' : 'unban_user',
        target_user_id: targetUserId,
        details: { is_banned: isBanned },
      });
      if (auditErr) {
        console.error('[admin-moderation] Audit log insert error:', auditErr);
        return jsonResponse(req, { error: 'Moderation audit logging failed' }, 500);
      }

      return jsonResponse(req, { success: true, isBanned }, 200);
    }

    if (action === 'set_verification_status') {
      const targetUserId = String(body.targetUserId ?? '').trim();
      const isVerified = body.isVerified === true;
      if (!UUID_REGEX.test(targetUserId)) {
        return jsonResponse(req, { error: 'Invalid targetUserId' }, 400);
      }

      const { error: authVerifyErr } = await adminClient.auth.admin.updateUserById(targetUserId, {
        email_confirm: isVerified,
      });
      if (authVerifyErr) {
        console.error('[admin-moderation] Auth email_confirm update warning:', authVerifyErr);
      }

      const { error: dbErr } = await adminClient
        .from('users')
        .update({
          is_email_verified: isVerified,
          updated_at: new Date().toISOString(),
        })
        .eq('id', targetUserId);
      if (dbErr) {
        return jsonResponse(req, { error: 'Database update failed' }, 500);
      }

      const { error: auditErr } = await adminClient.from('admin_audit_logs').insert({
        admin_id: adminId,
        action: isVerified ? 'verify_user' : 'unverify_user',
        target_user_id: targetUserId,
        details: { is_email_verified: isVerified },
      });
      if (auditErr) {
        console.error('[admin-moderation] Audit log insert error:', auditErr);
        return jsonResponse(req, { error: 'Moderation audit logging failed' }, 500);
      }

      return jsonResponse(req, { success: true, isVerified }, 200);
    }

    if (action === 'update_report_status') {
      const reportId = String(body.reportId ?? '').trim();
      const status = String(body.status ?? '').trim();
      if (
        !UUID_REGEX.test(reportId) ||
        !['pending', 'reviewed', 'resolved', 'resolved_banned', 'dismissed'].includes(status)
      ) {
        return jsonResponse(req, { error: 'Invalid report update parameters' }, 400);
      }

      const { error: dbErr } = await adminClient
        .from('reports')
        .update({ status })
        .eq('id', reportId);
      if (dbErr) {
        return jsonResponse(req, { error: 'Database update failed' }, 500);
      }

      const { error: auditErr } = await adminClient.from('admin_audit_logs').insert({
        admin_id: adminId,
        action: 'update_report_status',
        target_id: reportId,
        details: { status },
      });
      if (auditErr) {
        console.error('[admin-moderation] Audit log insert error:', auditErr);
        return jsonResponse(req, { error: 'Moderation audit logging failed' }, 500);
      }

      return jsonResponse(req, { success: true, status }, 200);
    }

    if (action === 'delete_proximity_room') {
      const roomId = String(body.roomId ?? '').trim();
      if (!UUID_REGEX.test(roomId)) {
        return jsonResponse(req, { error: 'Invalid roomId' }, 400);
      }

      const { error: delErr } = await adminClient
        .from('proximity_rooms')
        .delete()
        .eq('id', roomId);
      if (delErr) {
        return jsonResponse(req, { error: 'Database delete failed' }, 500);
      }

      const { error: auditErr } = await adminClient.from('admin_audit_logs').insert({
        admin_id: adminId,
        action: 'delete_proximity_room',
        target_id: roomId,
        details: { room_id: roomId },
      });
      if (auditErr) {
        console.error('[admin-moderation] Audit log insert error:', auditErr);
        return jsonResponse(req, { error: 'Moderation audit logging failed' }, 500);
      }

      return jsonResponse(req, { success: true, roomId }, 200);
    }

    return jsonResponse(req, { error: 'Unsupported moderation action' }, 400);
  } catch (err) {
    console.error('[admin-moderation] unexpected error:', err);
    return jsonResponse(req, { error: 'Internal server error' }, 500);
  }
});
