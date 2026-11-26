// AroundU Privileged Admin Moderation Edge Function
// Enforces Auth-layer user bans, session revocation, and audit logging.
// Deploy with: supabase functions deploy admin-moderation
// Optional CORS restriction (comma-separated origins):
//   supabase secrets set ALLOWED_ORIGINS=https://aroundu.app

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function resolveCorsHeaders(req: Request): Record<string, string> {
  const origin = (req.headers.get('Origin') ?? '').trim();
  const configuredRaw = (Deno.env.get('ALLOWED_ORIGINS') ?? '').trim();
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
      if (allowedList.includes(originLower) || isLocalOrigin) {
        allowOrigin = origin;
      }
    } else if (isLocalOrigin || originLower === 'https://aroundu.app') {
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

    const body = await req.json();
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

      const { error: dbErr } = await adminClient
        .from('users')
        .update({
          is_banned: isBanned,
          is_deleted: isBanned,
          is_ghost_mode: isBanned,
          updated_at: new Date().toISOString(),
        })
        .eq('id', targetUserId);
      if (dbErr) {
        return jsonResponse(req, { error: 'Database update failed' }, 500);
      }

      // Ban/unban at Supabase Auth level and revoke refresh sessions when banning
      await adminClient.auth.admin.updateUserById(targetUserId, {
        ban_duration: isBanned ? '876000h' : 'none',
      });
      if (isBanned) {
        try {
          await adminClient.auth.admin.signOut(targetUserId, 'global');
        } catch (_) {
          // Best-effort token revocation
        }
      }

      await adminClient.from('admin_audit_logs').insert({
        admin_id: adminId,
        action: isBanned ? 'ban_user' : 'unban_user',
        target_user_id: targetUserId,
        details: { is_banned: isBanned },
      });

      return jsonResponse(req, { success: true, isBanned }, 200);
    }

    if (action === 'set_verification_status') {
      const targetUserId = String(body.targetUserId ?? '').trim();
      const isVerified = body.isVerified === true;
      if (!UUID_REGEX.test(targetUserId)) {
        return jsonResponse(req, { error: 'Invalid targetUserId' }, 400);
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

      await adminClient.from('admin_audit_logs').insert({
        admin_id: adminId,
        action: isVerified ? 'verify_user' : 'unverify_user',
        target_user_id: targetUserId,
        details: { is_email_verified: isVerified },
      });

      return jsonResponse(req, { success: true, isVerified }, 200);
    }

    if (action === 'update_report_status') {
      const reportId = String(body.reportId ?? '').trim();
      const status = String(body.status ?? '').trim();
      if (!UUID_REGEX.test(reportId) || !['pending', 'reviewed', 'resolved', 'dismissed'].includes(status)) {
        return jsonResponse(req, { error: 'Invalid report update parameters' }, 400);
      }

      const { error: dbErr } = await adminClient
        .from('reports')
        .update({ status })
        .eq('id', reportId);
      if (dbErr) {
        return jsonResponse(req, { error: 'Database update failed' }, 500);
      }

      await adminClient.from('admin_audit_logs').insert({
        admin_id: adminId,
        action: 'update_report_status',
        target_id: reportId,
        details: { status },
      });

      return jsonResponse(req, { success: true, status }, 200);
    }

    return jsonResponse(req, { error: 'Unsupported moderation action' }, 400);
  } catch (err) {
    console.error('[admin-moderation] unexpected error:', err);
    return jsonResponse(req, { error: 'Internal server error' }, 500);
  }
});
