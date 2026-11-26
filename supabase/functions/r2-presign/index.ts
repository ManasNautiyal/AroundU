// AroundU Cloudflare R2 Presigned URL & Cleanup Edge Function
// Deploy with: supabase functions deploy r2-presign
// Configure secrets:
//   supabase secrets set R2_ACCOUNT_ID=... R2_ACCESS_KEY_ID=... R2_SECRET_ACCESS_KEY=... R2_BUCKET_NAME=aroundu-media R2_PUBLIC_DOMAIN=pub-xxx.r2.dev

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

const ALLOWED_FOLDERS = new Set(['profiles', 'chats']);
const ALLOWED_MIME_TYPES = new Set([
  'image/jpeg',
  'image/png',
  'image/webp',
  'image/gif',
]);
const MAX_UPLOAD_BYTES = 5 * 1024 * 1024; // 5 MB hard cap per image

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
  key,
  expiresSeconds = 300,
}: {
  method: 'PUT' | 'DELETE';
  accountId: string;
  accessKeyId: string;
  secretAccessKey: string;
  bucket: string;
  key: string;
  expiresSeconds?: number;
}): Promise<string> {
  const now = new Date();
  const amzDate = now.toISOString().replace(/[-:]/g, '').replace(/\.\d{3}Z$/, 'Z');
  const dateStamp = amzDate.slice(0, 8);
  const host = `${accountId}.r2.cloudflarestorage.com`;
  const credentialScope = `${dateStamp}/auto/s3/aws4_request`;
  const encodedKey = key.split('/').map(encodeURIComponent).join('/');
  const canonicalUri = `/${bucket}/${encodedKey}`;

  const queryParams = new URLSearchParams({
    'X-Amz-Algorithm': 'AWS4-HMAC-SHA256',
    'X-Amz-Credential': `${accessKeyId}/${credentialScope}`,
    'X-Amz-Date': amzDate,
    'X-Amz-Expires': String(expiresSeconds),
    'X-Amz-SignedHeaders': 'host',
  });
  queryParams.sort();

  const canonicalQuery = queryParams.toString();
  const canonicalHeaders = `host:${host}\n`;
  const canonicalRequest = [
    method,
    canonicalUri,
    canonicalQuery,
    canonicalHeaders,
    'host',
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

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    const authHeader = req.headers.get('Authorization');
    if (!authHeader) {
      return new Response(JSON.stringify({ error: 'Missing Authorization header' }), {
        status: 401,
        headers: { ...corsHeaders, 'content-type': 'application/json' },
      });
    }

    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const supabaseAnonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
    const supabase = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: authHeader } },
    });

    const { data: authData, error: authError } = await supabase.auth.getUser();
    if (authError || !authData.user) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), {
        status: 401,
        headers: { ...corsHeaders, 'content-type': 'application/json' },
      });
    }

    const body = await req.json();
    const action = String(body.action ?? 'upload');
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
      return new Response(JSON.stringify({ error: 'Forbidden storage key' }), {
        status: 403,
        headers: { ...corsHeaders, 'content-type': 'application/json' },
      });
    }

    const accountId = Deno.env.get('R2_ACCOUNT_ID') ?? '';
    const accessKeyId = Deno.env.get('R2_ACCESS_KEY_ID') ?? '';
    const secretAccessKey = Deno.env.get('R2_SECRET_ACCESS_KEY') ?? '';
    const bucket = Deno.env.get('R2_BUCKET_NAME') ?? 'aroundu-media';
    const publicDomain = Deno.env.get('R2_PUBLIC_DOMAIN') ?? '';

    if (!accountId || !accessKeyId || !secretAccessKey || !publicDomain) {
      return new Response(JSON.stringify({ error: 'R2 environment not configured' }), {
        status: 500,
        headers: { ...corsHeaders, 'content-type': 'application/json' },
      });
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
      return new Response(JSON.stringify({ deleted: delRes.ok }), {
        status: delRes.ok ? 200 : 502,
        headers: { ...corsHeaders, 'content-type': 'application/json' },
      });
    }

    const contentType = String(body.contentType ?? 'image/jpeg');
    const sizeBytes = Number(body.sizeBytes ?? 0);
    if (!ALLOWED_MIME_TYPES.has(contentType)) {
      return new Response(JSON.stringify({ error: 'Unsupported MIME type' }), {
        status: 400,
        headers: { ...corsHeaders, 'content-type': 'application/json' },
      });
    }
    if (sizeBytes <= 0 || sizeBytes > MAX_UPLOAD_BYTES) {
      return new Response(JSON.stringify({ error: 'File size exceeds 5 MB limit' }), {
        status: 400,
        headers: { ...corsHeaders, 'content-type': 'application/json' },
      });
    }

    const uploadUrl = await createPresignedR2Url({
      method: 'PUT',
      accountId,
      accessKeyId,
      secretAccessKey,
      bucket,
      key,
      expiresSeconds: 300,
    });

    return new Response(
      JSON.stringify({
        uploadUrl,
        publicUrl: `https://${publicDomain}/${key}`,
      }),
      {
        status: 200,
        headers: { ...corsHeaders, 'content-type': 'application/json' },
      },
    );
  } catch (err) {
    return new Response(JSON.stringify({ error: String(err) }), {
      status: 500,
      headers: { ...corsHeaders, 'content-type': 'application/json' },
    });
  }
});
