// AroundU Cloudflare R2 Presigned URL & Cleanup Edge Function
// Deploy with: supabase functions deploy r2-presign
// Configure secrets:
//   supabase secrets set R2_ACCOUNT_ID=... R2_ACCESS_KEY_ID=... R2_SECRET_ACCESS_KEY=... R2_BUCKET_NAME=aroundu-media R2_PUBLIC_DOMAIN=pub-xxx.r2.dev
// Optional production CORS restriction (comma-separated origins, once deployed to a domain/host):
//   supabase secrets set ALLOWED_ORIGINS=https://your-hosted-web-origin
// When ALLOWED_ORIGINS is set, set ALLOW_LOCALHOST_CORS=true only for local web testing.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const ALLOWED_FOLDERS = new Set(['profiles', 'posts', 'chats']);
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
const SAFE_FILENAME_REGEX = /^[a-zA-Z0-9._-]+$/;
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

function extractOwnedRoomChatKeyFromUrl(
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
    if (parts[0] !== 'chats' || parts[1] !== expectedSenderId) {
      return null;
    }
    return decodedPath;
  } catch {
    return null;
  }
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
    const authHeader = req.headers.get('Authorization') ?? '';
    const token = authHeader.replace(/^Bearer\s+/i, '').trim();
    if (!token) {
      return jsonResponse(req, { error: 'Missing Authorization header' }, 401);
    }

    const supabaseUrl = (Deno.env.get('SUPABASE_URL') ?? '').trim();
    const supabaseAnonKey = (
      Deno.env.get('SUPABASE_ANON_KEY') ?? req.headers.get('apikey') ?? ''
    ).trim();
    if (!supabaseUrl || !supabaseAnonKey) {
      return jsonResponse(req, { error: 'Server environment misconfigured' }, 500);
    }

    const supabase = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
    });

    const { data: authData, error: authError } = await supabase.auth.getUser(token);
    if (authError || !authData.user) {
      return jsonResponse(req, { error: 'Unauthorized' }, 401);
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

    const action = String(body.action ?? 'upload').trim();
    if (!['upload', 'delete', 'delete_user_media', 'delete_room_media'].includes(action)) {
      return jsonResponse(req, { error: 'Unsupported action' }, 400);
    }

    // Block restricted / banned users from obtaining presigned URLs or modifying storage
    const { data: callerProfile } = await supabase
      .from('users')
      .select('is_banned, is_deleted')
      .eq('id', authData.user.id)
      .maybeSingle();

    if (callerProfile?.is_banned === true) {
      return jsonResponse(req, { error: 'Account is restricted' }, 403);
    }
    if (callerProfile?.is_deleted === true && action !== 'delete_user_media') {
      return jsonResponse(req, { error: 'Account is deleted' }, 403);
    }

    // Per-user rate limit via DB helper (fail-closed on unexpected DB errors)
    const { data: withinLimit, error: rateErr } = await supabase.rpc('consume_rate_limit', {
      p_action: action === 'upload' ? 'r2_upload' : 'r2_delete',
      p_max_hits: action === 'upload' ? 30 : 60,
      p_window_seconds: 600,
    });
    if (rateErr) {
      if (rateErr.code !== 'PGRST202') {
        console.error('[r2-presign] consume_rate_limit error:', rateErr);
        return jsonResponse(req, { error: 'Rate limit service unavailable' }, 503);
      }
    } else if (withinLimit === false) {
      return jsonResponse(req, { error: 'Rate limit exceeded. Please try again shortly.' }, 429);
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

    if (action === 'delete_user_media') {
      const uid = authData.user.id;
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

      if (roomRow.creator_id !== authData.user.id) {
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

      // Only delete R2 objects inside chats/<sender_id>/ owned by that message sender
      const keysToDelete = Array.from(
        new Set(
          (msgRows ?? [])
            .map((r: { sender_id?: string | null; media_url?: string | null }) =>
              r?.media_url && r?.sender_id
                ? extractOwnedRoomChatKeyFromUrl(
                    String(r.media_url),
                    publicDomain,
                    String(r.sender_id).trim(),
                  )
                : null,
            )
            .filter((k: string | null): k is string => Boolean(k)),
        ),
      );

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

    const key = String(body.key ?? '').trim();
    const parts = key.split('/');
    const folder = parts[0] ?? '';
    const ownerUid = parts[1] ?? '';

    if (
      !isSafeStorageKey(key) ||
      !ALLOWED_FOLDERS.has(folder) ||
      ownerUid !== authData.user.id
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

    const contentType = String(body.contentType ?? 'image/jpeg').trim().toLowerCase();
    const sizeBytes = Number(body.sizeBytes ?? 0);
    if (!ALLOWED_MIME_TYPES.has(contentType)) {
      return jsonResponse(req, { error: 'Unsupported MIME type' }, 400);
    }

    const fileNameLower = (parts[2] ?? '').toLowerCase();
    const allowedExts = MIME_TO_EXTENSIONS[contentType] ?? [];
    if (!allowedExts.some((ext) => fileNameLower.endsWith(ext))) {
      return jsonResponse(req, { error: 'Filename extension does not match MIME type' }, 400);
    }

    if (!Number.isFinite(sizeBytes) || sizeBytes <= 0 || sizeBytes > MAX_UPLOAD_BYTES) {
      return jsonResponse(req, { error: 'File size exceeds 10 MB limit' }, 400);
    }

    const uploadUrl = await createPresignedR2Url({
      method: 'PUT',
      accountId,
      accessKeyId,
      secretAccessKey,
      bucket,
      key,
      signedHeaders: {
        'content-length': String(Math.floor(sizeBytes)),
        'content-type': contentType,
      },
      expiresSeconds: 300,
    });

    const encodedKey = key.split('/').map(encodeRfc3986).join('/');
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
