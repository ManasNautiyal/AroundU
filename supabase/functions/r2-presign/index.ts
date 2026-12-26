// AroundU Cloudflare R2 Presigned URL & Cleanup Edge Function
// Deploy with: supabase functions deploy r2-presign
// Configure secrets:
//   supabase secrets set R2_ACCOUNT_ID=... R2_ACCESS_KEY_ID=... R2_SECRET_ACCESS_KEY=... R2_BUCKET_NAME=aroundu-media R2_PUBLIC_DOMAIN=pub-xxx.r2.dev
// Optional production CORS restriction (comma-separated origins, once deployed to a domain/host):
//   supabase secrets set ALLOWED_ORIGINS=https://your-hosted-web-origin
// When ALLOWED_ORIGINS is set, set ALLOW_LOCALHOST_CORS=true only for local web testing.
// Scheduled cleanup: set CRON_SECRET to a long random value, store the same value
// in Supabase Vault as `r2_cleanup_cron_secret`, and let the pg_cron job
// `aroundu-cleanup-r2-room-media` call action `cleanup_expired_room_media`.
// The caller sends the secret in the `x-cron-secret` header.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

// `rooms/` holds media from temporary proximity rooms (deleted when the room
// expires). `chats/` holds direct-message media and older room media.
const ALLOWED_FOLDERS = new Set(['profiles', 'posts', 'chats', 'rooms']);
const ALLOWED_MIME_TYPES = new Set([
  'image/jpeg',
  'image/png',
  'image/webp',
  'image/gif',
]);
const MIME_TO_EXTENSIONS: Record<string, string[]> = {
  'image/jpeg': ['.jpg', '.jpeg'],
  'image/png': ['.png'],
  'image/webp': ['.webp'],
  'image/gif': ['.gif'],
};
const MAX_UPLOAD_BYTES = 10 * 1024 * 1024; // 10 MB hard cap per image
const MAX_BATCH_UPLOAD_ITEMS = 10;
const CLEANUP_ROOM_BATCH_SIZE = 50;
const SAFE_FILENAME_REGEX = /^[a-zA-Z0-9._-]+$/;
const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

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

function encodeRfc3986(input: string): string {
  return encodeURIComponent(input).replace(
    /[!'()*]/g,
    (ch) => `%${ch.charCodeAt(0).toString(16).toUpperCase()}`,
  );
}

function decodeXmlEntities(input: string): string {
  return input
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'");
}

async function hmacSha256(keyBytes: Uint8Array, message: string): Promise<Uint8Array> {
  const cryptoKey = await crypto.subtle.importKey(
    'raw',
    keyBytes,
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('HMAC', cryptoKey, new TextEncoder().encode(message));
  return new Uint8Array(sig);
}

async function sha256Hex(input: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(input));
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

function toHex(bytes: Uint8Array): string {
  return Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

async function getSigningKey(
  secretAccessKey: string,
  dateStamp: string,
): Promise<Uint8Array> {
  const kDate = await hmacSha256(new TextEncoder().encode(`AWS4${secretAccessKey}`), dateStamp);
  const kRegion = await hmacSha256(kDate, 'auto');
  const kService = await hmacSha256(kRegion, 's3');
  return await hmacSha256(kService, 'aws4_request');
}

async function createPresignedR2Url({
  method,
  accountId,
  accessKeyId,
  secretAccessKey,
  bucket,
  key = '',
  extraQueryParams = {},
  signedHeaders = {},
  expiresSeconds = 300,
}: {
  method: 'GET' | 'PUT' | 'DELETE';
  accountId: string;
  accessKeyId: string;
  secretAccessKey: string;
  bucket: string;
  key?: string;
  extraQueryParams?: Record<string, string>;
  signedHeaders?: Record<string, string>;
  expiresSeconds?: number;
}): Promise<string> {
  const now = new Date();
  const amzDate = now.toISOString().replace(/[-:]/g, '').replace(/\.\d{3}Z$/, 'Z');
  const dateStamp = amzDate.slice(0, 8);
  const host = `${accountId}.r2.cloudflarestorage.com`;
  const credentialScope = `${dateStamp}/auto/s3/aws4_request`;
  const encodedKey = key
    ? key.split('/').map(encodeRfc3986).join('/')
    : '';
  const canonicalUri = encodedKey ? `/${bucket}/${encodedKey}` : `/${bucket}`;

  const allSignedHeaders: Record<string, string> = { host };
  for (const [hdrKey, hdrVal] of Object.entries(signedHeaders)) {
    const cleanKey = hdrKey.trim().toLowerCase();
    if (cleanKey) {
      allSignedHeaders[cleanKey] = String(hdrVal).trim();
    }
  }
  const sortedHeaderNames = Object.keys(allSignedHeaders).sort();
  const signedHeadersParam = sortedHeaderNames.join(';');
  const canonicalHeaders = sortedHeaderNames
    .map((h) => `${h}:${allSignedHeaders[h]}\n`)
    .join('');

  const queryParams: Record<string, string> = {
    ...extraQueryParams,
    'X-Amz-Algorithm': 'AWS4-HMAC-SHA256',
    'X-Amz-Credential': `${accessKeyId}/${credentialScope}`,
    'X-Amz-Date': amzDate,
    'X-Amz-Expires': String(expiresSeconds),
    'X-Amz-SignedHeaders': signedHeadersParam,
  };

  const canonicalQuery = Object.entries(queryParams)
    .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))
    .map(([k, v]) => `${encodeRfc3986(k)}=${encodeRfc3986(v)}`)
    .join('&');

  const canonicalRequest = [
    method,
    canonicalUri,
    canonicalQuery,
    canonicalHeaders,
    signedHeadersParam,
    'UNSIGNED-PAYLOAD',
  ].join('\n');

  const stringToSign = [
    'AWS4-HMAC-SHA256',
    amzDate,
    credentialScope,
    await sha256Hex(canonicalRequest),
  ].join('\n');

  const signingKey = await getSigningKey(secretAccessKey, dateStamp);
  const signature = toHex(await hmacSha256(signingKey, stringToSign));
  return `https://${host}${canonicalUri}?${canonicalQuery}&X-Amz-Signature=${signature}`;
}

function isSafeStorageKey(key: string): boolean {
  if (!key || key.length > 256 || key.includes('\\') || key.includes('..') || key.includes('\0')) {
    return false;
  }
  const lower = key.toLowerCase();
  if (lower.includes('%2e') || lower.includes('%2f') || lower.includes('%5c')) {
    return false;
  }
  const parts = key.split('/');
  if (parts.length !== 3) return false;
  const [folder, ownerUid, fileName] = parts;
  return (
    ALLOWED_FOLDERS.has(folder) &&
    ownerUid.length >= 3 &&
    SAFE_FILENAME_REGEX.test(ownerUid) &&
    fileName.length >= 1 &&
    SAFE_FILENAME_REGEX.test(fileName)
  );
}

function extractOwnedChatKeyFromUrl(
  rawUrl: string,
  publicDomain: string,
  expectedSenderId: string,
): string | null {
  try {
    const parsed = new URL(rawUrl.trim());
    if (parsed.protocol !== 'https:') return null;
    const host = parsed.hostname.toLowerCase();
    if (host !== publicDomain.toLowerCase()) {
      return null;
    }
    const decodedPath = decodeURIComponent(parsed.pathname.replace(/^\/+/, ''));
    if (!isSafeStorageKey(decodedPath)) return null;
    const parts = decodedPath.split('/');
    const folder = parts[0] ?? '';
    if ((folder !== 'chats' && folder !== 'rooms') || parts[1] !== expectedSenderId) {
      return null;
    }
    return decodedPath;
  } catch {
    return null;
  }
}

function validateUploadSpec({
  key,
  contentType,
  sizeBytes,
  expectedUid,
}: {
  key: string;
  contentType: string;
  sizeBytes: number;
  expectedUid: string;
}): { ok: true; key: string; contentType: string; sizeBytes: number } | { ok: false; status: number; error: string } {
  const parts = key.split('/');
  const folder = parts[0] ?? '';
  const ownerUid = parts[1] ?? '';

  if (
    !isSafeStorageKey(key) ||
    !ALLOWED_FOLDERS.has(folder) ||
    ownerUid !== expectedUid
  ) {
    return { ok: false, status: 403, error: 'Forbidden storage key' };
  }

  if (!ALLOWED_MIME_TYPES.has(contentType)) {
    return { ok: false, status: 400, error: 'Unsupported MIME type' };
  }

  const fileNameLower = (parts[2] ?? '').toLowerCase();
  const allowedExts = MIME_TO_EXTENSIONS[contentType] ?? [];
  if (!allowedExts.some((ext) => fileNameLower.endsWith(ext))) {
    return { ok: false, status: 400, error: 'Filename extension does not match MIME type' };
  }

  if (!Number.isFinite(sizeBytes) || sizeBytes <= 0 || sizeBytes > MAX_UPLOAD_BYTES) {
    return { ok: false, status: 400, error: 'File size exceeds 10 MB limit' };
  }

  return { ok: true, key, contentType, sizeBytes: Math.floor(sizeBytes) };
}

function collectChatKeysFromMessages(
  rows: Array<{ sender_id?: string | null; media_url?: string | null }> | null,
  publicDomain: string,
): string[] {
  return Array.from(
    new Set(
      (rows ?? [])
        .map((r) =>
          r?.media_url && r?.sender_id
            ? extractOwnedChatKeyFromUrl(
                String(r.media_url),
                publicDomain,
                String(r.sender_id).trim(),
              )
            : null,
        )
        .filter((k: string | null): k is string => Boolean(k)),
    ),
  );
}

async function deleteR2Keys({
  accountId,
  accessKeyId,
  secretAccessKey,
  bucket,
  keys,
}: {
  accountId: string;
  accessKeyId: string;
  secretAccessKey: string;
  bucket: string;
  keys: string[];
}): Promise<number> {
  let deletedCount = 0;
  for (let i = 0; i < keys.length; i += 10) {
    const batch = keys.slice(i, i + 10);
    const results = await Promise.all(
      batch.map(async (k) => {
        const deleteUrl = await createPresignedR2Url({
          method: 'DELETE',
          accountId,
          accessKeyId,
          secretAccessKey,
          bucket,
          key: k,
          expiresSeconds: 60,
        });
        const res = await fetch(deleteUrl, { method: 'DELETE' });
        return res.ok;
      }),
    );
    deletedCount += results.filter(Boolean).length;
  }
  return deletedCount;
}

async function deleteR2Prefix({
  accountId,
  accessKeyId,
  secretAccessKey,
  bucket,
  prefix,
}: {
  accountId: string;
  accessKeyId: string;
  secretAccessKey: string;
  bucket: string;
  prefix: string;
}): Promise<number> {
  let deletedCount = 0;
  let continuationToken: string | null = null;

  do {
    const extraQueryParams: Record<string, string> = {
      'list-type': '2',
      prefix,
    };
    if (continuationToken) {
      extraQueryParams['continuation-token'] = continuationToken;
    }

    const listUrl = await createPresignedR2Url({
      method: 'GET',
      accountId,
      accessKeyId,
      secretAccessKey,
      bucket,
      extraQueryParams,
      expiresSeconds: 60,
    });

    const listRes = await fetch(listUrl);
    if (!listRes.ok) {
      break;
    }

    const xml = await listRes.text();
    const keys: string[] = [];
    const keyRegex = /<Key>([^<]+)<\/Key>/g;
    let match: RegExpExecArray | null;
    while ((match = keyRegex.exec(xml)) !== null) {
      const k = decodeXmlEntities(match[1]);
      if (k.startsWith(prefix)) {
        keys.push(k);
      }
    }

    deletedCount += await deleteR2Keys({
      accountId,
      accessKeyId,
      secretAccessKey,
      bucket,
      keys,
    });

    const isTruncated = /<IsTruncated>true<\/IsTruncated>/i.test(xml);
    const nextTokenMatch = /<NextContinuationToken>([^<]+)<\/NextContinuationToken>/i.exec(xml);
    continuationToken = isTruncated && nextTokenMatch
      ? decodeXmlEntities(nextTokenMatch[1])
      : null;
  } while (continuationToken);

  return deletedCount;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: resolveCorsHeaders(req) });
  }
  if (req.method !== 'POST') {
    return jsonResponse(req, { error: 'Method not allowed' }, 405);
  }

  try {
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

    const action = String(body.action ?? 'upload').trim();
    if (
      ![
        'upload',
        'upload_batch',
        'delete',
        'delete_user_media',
        'delete_room_media',
        'delete_match_media',
        'cleanup_expired_room_media',
      ].includes(action)
    ) {
      return jsonResponse(req, { error: 'Unsupported action' }, 400);
    }

    const supabaseUrl = (Deno.env.get('SUPABASE_URL') ?? '').trim();
    const supabaseAnonKey = (
      Deno.env.get('SUPABASE_ANON_KEY') ?? req.headers.get('apikey') ?? ''
    ).trim();
    const serviceRoleKey = (Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '').trim();
    const cronSecret = (Deno.env.get('CRON_SECRET') ?? '').trim();
    const providedCronSecret = (req.headers.get('x-cron-secret') ?? '').trim();

    if (!supabaseUrl || !supabaseAnonKey) {
      return jsonResponse(req, { error: 'Server environment misconfigured' }, 500);
    }

    const accountId = (Deno.env.get('R2_ACCOUNT_ID') ?? '').trim();
    const accessKeyId = (Deno.env.get('R2_ACCESS_KEY_ID') ?? '').trim();
    const secretAccessKey = (Deno.env.get('R2_SECRET_ACCESS_KEY') ?? '').trim();
    const bucket = (Deno.env.get('R2_BUCKET_NAME') ?? 'aroundu-media').trim();
    const publicDomain = (Deno.env.get('R2_PUBLIC_DOMAIN') ?? '')
      .split('#')[0]
      .trim()
      .replace(/^https?:\/\//i, '')
      .replace(/\/+$/, '');

    if (!accountId || !accessKeyId || !secretAccessKey || !publicDomain) {
      return jsonResponse(req, { error: 'R2 environment not configured' }, 500);
    }

    const isCronAuthorized =
      action === 'cleanup_expired_room_media' &&
      cronSecret.length > 0 &&
      providedCronSecret.length > 0 &&
      constantTimeEqual(providedCronSecret, cronSecret);

    let supabase = createClient(supabaseUrl, supabaseAnonKey);
    let callerUid = '';

    if (!isCronAuthorized) {
      const authHeader = req.headers.get('Authorization') ?? '';
      const token = authHeader.replace(/^Bearer\s+/i, '').trim();
      if (!token) {
        if (action === 'cleanup_expired_room_media') {
          const reason =
            cronSecret.length === 0
              ? 'CRON_SECRET is not set on the server'
              : providedCronSecret.length === 0
                ? 'Missing x-cron-secret header'
                : 'x-cron-secret does not match CRON_SECRET';
          console.error(`[r2-presign] cleanup auth failed: ${reason}`);
          return jsonResponse(req, { error: `Cron authorization failed: ${reason}` }, 401);
        }
        return jsonResponse(req, { error: 'Missing Authorization header' }, 401);
      }

      supabase = createClient(supabaseUrl, supabaseAnonKey, {
        global: { headers: { Authorization: `Bearer ${token}` } },
      });

      const { data: authData, error: authError } = await supabase.auth.getUser(token);
      if (authError || !authData.user) {
        return jsonResponse(req, { error: 'Unauthorized' }, 401);
      }
      callerUid = authData.user.id;

      // Block restricted / banned users from obtaining presigned URLs or modifying storage
      const { data: callerProfile } = await supabase
        .from('users')
        .select('is_banned, is_deleted')
        .eq('id', callerUid)
        .maybeSingle();

      if (callerProfile?.is_banned === true) {
        return jsonResponse(req, { error: 'Account is restricted' }, 403);
      }
      if (callerProfile?.is_deleted === true && action !== 'delete_user_media') {
        return jsonResponse(req, { error: 'Account is deleted' }, 403);
      }

      // Per-user rate limit via service-role DB helper (fail-closed)
      const isUploadAction = action === 'upload' || action === 'upload_batch';
      if (!serviceRoleKey) {
        console.error('[r2-presign] SUPABASE_SERVICE_ROLE_KEY missing; failing closed.');
        return jsonResponse(req, { error: 'Rate limit service unavailable' }, 503);
      }
      const hitCost =
        action === 'upload_batch' && Array.isArray(body.items)
          ? Math.min(Math.max(body.items.length, 1), MAX_BATCH_UPLOAD_ITEMS)
          : 1;
      const rateClient = createClient(supabaseUrl, serviceRoleKey);
      const { data: withinLimit, error: rateErr } = await rateClient.rpc('consume_user_rate_limit', {
        p_user_id: callerUid,
        p_action: isUploadAction ? 'r2_upload' : 'r2_delete',
        p_max_hits: isUploadAction ? 30 : 60,
        p_window_seconds: 600,
        p_hits: hitCost,
      });
      if (rateErr) {
        console.error('[r2-presign] consume_user_rate_limit error:', rateErr);
        return jsonResponse(req, { error: 'Rate limit service unavailable' }, 503);
      }
      if (withinLimit === false) {
        return jsonResponse(req, { error: 'Rate limit exceeded. Please try again shortly.' }, 429);
      }
    }

    if (action === 'cleanup_expired_room_media') {
      if (!isCronAuthorized) {
        const { data: isAdmin } = await supabase.rpc('is_admin_user');
        if (isAdmin !== true) {
          return jsonResponse(req, { error: 'Forbidden' }, 403);
        }
      }
      if (!serviceRoleKey) {
        return jsonResponse(req, { error: 'Service role not configured' }, 500);
      }
      const adminClient = createClient(supabaseUrl, serviceRoleKey);
      const cutoffIso = new Date(Date.now() - 48 * 60 * 60 * 1000).toISOString();
      const pageSize = 1000;
      let expiredRooms = 0;
      let deletedCount = 0;

      // Delete R2 media first, then the room row. Keep a room when its media
      // delete fails so the next run can retry. Do not prune rooms elsewhere
      // before this step, or their R2 files become orphans.
      while (true) {
        const { data: expiredRoomRows, error: roomErr } = await adminClient
          .from('proximity_rooms')
          .select('id')
          .lt('created_at', cutoffIso)
          .order('created_at', { ascending: true })
          .limit(CLEANUP_ROOM_BATCH_SIZE);
        if (roomErr) {
          console.error('[r2-presign] cleanup room query failed:', roomErr);
          return jsonResponse(req, { error: 'Room cleanup failed' }, 500);
        }
        const roomIds = (expiredRoomRows ?? [])
          .map((r: { id?: string | null }) => String(r?.id ?? '').trim())
          .filter((id: string) => UUID_REGEX.test(id));
        if (roomIds.length === 0) break;

        const keysToDelete = new Set<string>();
        let msgFrom = 0;
        while (true) {
          const { data: msgRows, error: msgErr } = await adminClient
            .from('proximity_room_messages')
            .select('sender_id, media_url')
            .in('room_id', roomIds)
            .not('media_url', 'is', null)
            .order('id', { ascending: true })
            .range(msgFrom, msgFrom + pageSize - 1);
          if (msgErr) {
            console.error('[r2-presign] cleanup message query failed:', msgErr);
            return jsonResponse(req, { error: 'Room cleanup failed' }, 500);
          }
          for (const key of collectChatKeysFromMessages(msgRows, publicDomain)) {
            keysToDelete.add(key);
          }
          if (!msgRows || msgRows.length < pageSize) break;
          msgFrom += pageSize;
        }

        const keys = Array.from(keysToDelete);
        const deletedForBatch = keys.length > 0
          ? await deleteR2Keys({
              accountId,
              accessKeyId,
              secretAccessKey,
              bucket,
              keys,
            })
          : 0;
        if (deletedForBatch < keys.length) {
          console.error(
            `[r2-presign] cleanup R2 delete incomplete (${deletedForBatch}/${keys.length}); rooms kept for retry.`,
          );
          return jsonResponse(req, { error: 'Room media cleanup incomplete; will retry' }, 502);
        }
        deletedCount += deletedForBatch;

        // proximity_room_messages rows cascade-delete with their room.
        const { error: deleteErr } = await adminClient
          .from('proximity_rooms')
          .delete()
          .in('id', roomIds);
        if (deleteErr) {
          console.error('[r2-presign] cleanup room delete failed:', deleteErr);
          return jsonResponse(req, { error: 'Room cleanup failed' }, 500);
        }
        expiredRooms += roomIds.length;
        if (roomIds.length < CLEANUP_ROOM_BATCH_SIZE) break;
      }

      // Prunes rate limits and old connection requests. Rooms were pruned above.
      await adminClient.rpc('cleanup_stale_ephemeral_data');
      return jsonResponse(
        req,
        { cleaned: true, expiredRooms, deletedMediaCount: deletedCount },
        200,
      );
    }

    if (action === 'delete_user_media') {
      const uid = callerUid;
      const counts = await Promise.all(
        Array.from(ALLOWED_FOLDERS).map((folder) =>
          deleteR2Prefix({
            accountId,
            accessKeyId,
            secretAccessKey,
            bucket,
            prefix: `${folder}/${uid}/`,
          }),
        ),
      );
      const deletedCount = counts.reduce((sum, n) => sum + n, 0);
      return jsonResponse(req, { deleted: true, deletedCount }, 200);
    }

    if (action === 'delete_room_media') {
      const roomId = String(body.roomId ?? '').trim();
      if (!roomId || !UUID_REGEX.test(roomId)) {
        return jsonResponse(req, { error: 'Invalid roomId' }, 400);
      }

      const { data: roomRow, error: roomErr } = await supabase
        .from('proximity_rooms')
        .select('id, creator_id')
        .eq('id', roomId)
        .maybeSingle();

      if (roomErr || !roomRow) {
        return jsonResponse(req, { deleted: true, deletedCount: 0 }, 200);
      }

      if (roomRow.creator_id !== callerUid) {
        const { data: isAdmin } = await supabase.rpc('is_admin_user');
        if (isAdmin !== true) {
          return jsonResponse(req, { error: 'Forbidden' }, 403);
        }
      }

      const { data: msgRows } = await supabase
        .from('proximity_room_messages')
        .select('sender_id, media_url')
        .eq('room_id', roomId)
        .not('media_url', 'is', null)
        .limit(500);

      const keysToDelete = collectChatKeysFromMessages(msgRows, publicDomain);
      const deletedCount = keysToDelete.length > 0
        ? await deleteR2Keys({
            accountId,
            accessKeyId,
            secretAccessKey,
            bucket,
            keys: keysToDelete,
          })
        : 0;

      return jsonResponse(req, { deleted: true, deletedCount }, 200);
    }

    if (action === 'delete_match_media') {
      const matchId = String(body.matchId ?? '').trim();
      const deletedOnly = body.deletedOnly === true;
      if (!matchId || !UUID_REGEX.test(matchId)) {
        return jsonResponse(req, { error: 'Invalid matchId' }, 400);
      }

      const { data: matchRow, error: matchErr } = await supabase
        .from('matches')
        .select('id, user1_id, user2_id, user1_deleted_at, user2_deleted_at')
        .eq('id', matchId)
        .maybeSingle();

      if (matchErr || !matchRow) {
        return jsonResponse(req, { deleted: true, deletedCount: 0 }, 200);
      }

      let callerIsAdmin = false;
      if (matchRow.user1_id !== callerUid && matchRow.user2_id !== callerUid) {
        const { data: isAdmin } = await supabase.rpc('is_admin_user');
        if (isAdmin !== true) {
          return jsonResponse(req, { error: 'Forbidden' }, 403);
        }
        callerIsAdmin = true;
      }

      let cutoffIso: string | null = null;
      let callerOnly = !deletedOnly && !callerIsAdmin;
      if (deletedOnly) {
        const peerId = matchRow.user1_id === callerUid
          ? matchRow.user2_id
          : matchRow.user1_id;
        let peerDeleted = false;
        const adminClient = createClient(supabaseUrl, serviceRoleKey);
        const { data: peerRow } = await adminClient
          .from('users')
          .select('is_deleted')
          .eq('id', peerId)
          .maybeSingle();
        peerDeleted = !peerRow || peerRow.is_deleted === true;
        if (!peerDeleted) {
          const u1Del = matchRow.user1_deleted_at ? Date.parse(String(matchRow.user1_deleted_at)) : NaN;
          const u2Del = matchRow.user2_deleted_at ? Date.parse(String(matchRow.user2_deleted_at)) : NaN;
          if (!Number.isFinite(u1Del) || !Number.isFinite(u2Del)) {
            return jsonResponse(req, { deleted: true, deletedCount: 0, skipped: 'peer_active' }, 200);
          }
          cutoffIso = new Date(Math.min(u1Del, u2Del)).toISOString();
        }
      }

      let msgQuery = supabase
        .from('messages')
        .select('sender_id, media_url')
        .eq('match_id', matchId)
        .not('media_url', 'is', null);
      if (callerOnly) {
        msgQuery = msgQuery.eq('sender_id', callerUid);
      }
      if (cutoffIso) {
        msgQuery = msgQuery.lte('created_at', cutoffIso);
      }
      const { data: msgRows } = await msgQuery.limit(1000);

      const keysToDelete = collectChatKeysFromMessages(msgRows, publicDomain);
      const deletedCount = keysToDelete.length > 0
        ? await deleteR2Keys({
            accountId,
            accessKeyId,
            secretAccessKey,
            bucket,
            keys: keysToDelete,
          })
        : 0;

      return jsonResponse(req, { deleted: true, deletedCount }, 200);
    }

    if (action === 'upload_batch') {
      const rawItems = body.items;
      if (!Array.isArray(rawItems) || rawItems.length === 0 || rawItems.length > MAX_BATCH_UPLOAD_ITEMS) {
        return jsonResponse(
          req,
          { error: `items must contain between 1 and ${MAX_BATCH_UPLOAD_ITEMS} entries` },
          400,
        );
      }

      const validatedItems: Array<{ key: string; contentType: string; sizeBytes: number }> = [];
      for (const entry of rawItems) {
        if (!entry || typeof entry !== 'object' || Array.isArray(entry)) {
          return jsonResponse(req, { error: 'Invalid batch item' }, 400);
        }
        const item = entry as Record<string, unknown>;
        const check = validateUploadSpec({
          key: String(item.key ?? '').trim(),
          contentType: String(item.contentType ?? 'image/jpeg').trim().toLowerCase(),
          sizeBytes: Number(item.sizeBytes ?? 0),
          expectedUid: callerUid,
        });
        if (!check.ok) {
          return jsonResponse(req, { error: check.error }, check.status);
        }
        validatedItems.push({
          key: check.key,
          contentType: check.contentType,
          sizeBytes: check.sizeBytes,
        });
      }

      const items = await Promise.all(
        validatedItems.map(async (item) => {
          const uploadUrl = await createPresignedR2Url({
            method: 'PUT',
            accountId,
            accessKeyId,
            secretAccessKey,
            bucket,
            key: item.key,
            signedHeaders: {
              'content-length': String(item.sizeBytes),
              'content-type': item.contentType,
            },
            expiresSeconds: 300,
          });
          const encodedKey = item.key.split('/').map(encodeRfc3986).join('/');
          return {
            key: item.key,
            uploadUrl,
            publicUrl: `https://${publicDomain}/${encodedKey}`,
          };
        }),
      );

      return jsonResponse(req, { items }, 200);
    }

    const key = String(body.key ?? '').trim();
    const parts = key.split('/');
    const folder = parts[0] ?? '';
    const ownerUid = parts[1] ?? '';

    if (
      !isSafeStorageKey(key) ||
      !ALLOWED_FOLDERS.has(folder) ||
      ownerUid !== callerUid
    ) {
      return jsonResponse(req, { error: 'Forbidden storage key' }, 403);
    }

    if (action === 'delete') {
      const deleteUrl = await createPresignedR2Url({
        method: 'DELETE',
        accountId,
        accessKeyId,
        secretAccessKey,
        bucket,
        key,
        expiresSeconds: 60,
      });
      const delRes = await fetch(deleteUrl, { method: 'DELETE' });
      return jsonResponse(req, { deleted: delRes.ok }, delRes.ok ? 200 : 502);
    }

    const check = validateUploadSpec({
      key,
      contentType: String(body.contentType ?? 'image/jpeg').trim().toLowerCase(),
      sizeBytes: Number(body.sizeBytes ?? 0),
      expectedUid: callerUid,
    });
    if (!check.ok) {
      return jsonResponse(req, { error: check.error }, check.status);
    }

    const uploadUrl = await createPresignedR2Url({
      method: 'PUT',
      accountId,
      accessKeyId,
      secretAccessKey,
      bucket,
      key: check.key,
      signedHeaders: {
        'content-length': String(check.sizeBytes),
        'content-type': check.contentType,
      },
      expiresSeconds: 300,
    });

    const encodedKey = check.key.split('/').map(encodeRfc3986).join('/');
    return jsonResponse(
      req,
      {
        uploadUrl,
        publicUrl: `https://${publicDomain}/${encodedKey}`,
      },
      200,
    );
  } catch (err) {
    console.error('[r2-presign] unexpected error:', err);
    return jsonResponse(req, { error: 'Internal server error' }, 500);
  }
});
