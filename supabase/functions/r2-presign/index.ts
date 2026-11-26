// AroundU Cloudflare R2 Presigned URL & Cleanup Edge Function
// Deploy with: supabase functions deploy r2-presign
// Configure secrets:
//   supabase secrets set R2_ACCOUNT_ID=... R2_ACCESS_KEY_ID=... R2_SECRET_ACCESS_KEY=... R2_BUCKET_NAME=aroundu-media R2_PUBLIC_DOMAIN=pub-xxx.r2.dev

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const ALLOWED_FOLDERS = new Set(['profiles', 'posts', 'chats']);
const ALLOWED_MIME_TYPES = new Set([
  'image/jpeg',
  'image/png',
  'image/webp',
  'image/gif',
]);
const MAX_UPLOAD_BYTES = 10 * 1024 * 1024; // 10 MB hard cap per image

function jsonResponse(payload: unknown, status = 200): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, 'content-type': 'application/json' },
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

function extractOwnedMediaKeyFromUrl(rawUrl: string, publicDomain: string): string | null {
  try {
    const parsed = new URL(rawUrl.trim());
    const host = parsed.hostname.toLowerCase();
    if (host !== publicDomain.toLowerCase() && !host.endsWith('.r2.dev')) {
      return null;
    }
    const decodedPath = decodeURIComponent(parsed.pathname.replace(/^\/+/, ''));
    const parts = decodedPath.split('/');
    const folder = parts[0] ?? '';
    if (parts.length < 3 || !ALLOWED_FOLDERS.has(folder) || decodedPath.includes('..')) {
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
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    const authHeader = req.headers.get('Authorization') ?? '';
    const token = authHeader.replace(/^Bearer\s+/i, '').trim();
    if (!token) {
      return jsonResponse({ error: 'Missing Authorization header' }, 401);
    }

    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const supabaseAnonKey =
      Deno.env.get('SUPABASE_ANON_KEY') ?? req.headers.get('apikey') ?? '';
    const supabase = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
    });

    const { data: authData, error: authError } = await supabase.auth.getUser(token);
    if (authError || !authData.user) {
      return jsonResponse({ error: 'Unauthorized' }, 401);
    }

    const body = await req.json();
    const action = String(body.action ?? 'upload');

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
      return jsonResponse({ error: 'R2 environment not configured' }, 500);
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
      return jsonResponse({ deleted: true, deletedCount }, 200);
    }

    if (action === 'delete_room_media') {
      const roomId = String(body.roomId ?? '').trim();
      if (!roomId) {
        return jsonResponse({ error: 'Missing roomId' }, 400);
      }

      const { data: roomRow, error: roomErr } = await supabase
        .from('proximity_rooms')
        .select('id, creator_id')
        .eq('id', roomId)
        .maybeSingle();

      if (roomErr || !roomRow) {
        return jsonResponse({ deleted: true, deletedCount: 0 }, 200);
      }

      if (roomRow.creator_id !== authData.user.id) {
        const { data: isAdmin } = await supabase.rpc('is_admin_user');
        if (isAdmin !== true) {
          return jsonResponse({ error: 'Forbidden' }, 403);
        }
      }

      const { data: msgRows } = await supabase
        .from('proximity_room_messages')
        .select('media_url')
        .eq('room_id', roomId)
        .not('media_url', 'is', null)
        .limit(500);

      const keysToDelete = Array.from(
        new Set(
          (msgRows ?? [])
            .map((r: { media_url?: string | null }) =>
              r?.media_url ? extractOwnedMediaKeyFromUrl(String(r.media_url), publicDomain) : null,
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

      return jsonResponse({ deleted: true, deletedCount }, 200);
    }

    const key = String(body.key ?? '').trim();
    const parts = key.split('/');
    const folder = parts[0] ?? '';
    const ownerUid = parts[1] ?? '';

    if (
      parts.length < 3 ||
      !ALLOWED_FOLDERS.has(folder) ||
      ownerUid !== authData.user.id ||
      key.includes('..')
    ) {
      return jsonResponse({ error: 'Forbidden storage key' }, 403);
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
      return jsonResponse({ deleted: delRes.ok }, delRes.ok ? 200 : 502);
    }

    const contentType = String(body.contentType ?? 'image/jpeg').trim();
    const sizeBytes = Number(body.sizeBytes ?? 0);
    if (!ALLOWED_MIME_TYPES.has(contentType)) {
      return jsonResponse({ error: 'Unsupported MIME type' }, 400);
    }
    if (!Number.isFinite(sizeBytes) || sizeBytes <= 0 || sizeBytes > MAX_UPLOAD_BYTES) {
      return jsonResponse({ error: 'File size exceeds 10 MB limit' }, 400);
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
      {
        uploadUrl,
        publicUrl: `https://${publicDomain}/${encodedKey}`,
      },
      200,
    );
  } catch (err) {
    return jsonResponse({ error: String(err) }, 500);
  }
});
