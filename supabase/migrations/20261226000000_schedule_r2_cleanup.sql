-- Schedule Cloudflare R2 cleanup of expired room media from Supabase.
-- Run this in Supabase Dashboard -> SQL Editor -> New query -> Run.
-- It is idempotent: safe to run more than once.
--
-- One-time setup:
--   1. Enable `pg_cron` and `pg_net` in Dashboard -> Database -> Extensions.
--   2. Set the same secret in both places:
--      supabase secrets set CRON_SECRET="<long-random-secret>"
--      SELECT vault.create_secret('<same long-random-secret>', 'r2_cleanup_cron_secret');
--   3. Optional: store a different function URL in Vault as
--      `r2_cleanup_function_url` (defaults to the project's r2-presign URL).
--
-- After setup, `aroundu-cleanup-r2-room-media` runs every 6 hours. It calls the
-- `r2-presign` Edge Function action `cleanup_expired_room_media` with the
-- `x-cron-secret` header. The function deletes R2 room media from expired rooms
-- and then deletes those room rows. The DB-only job must NOT delete rooms first,
-- or their R2 files become orphans. Apply `r2-lifecycle.json` to the bucket to
-- expire orphaned `rooms/` media after 90 days.

CREATE OR REPLACE FUNCTION private.invoke_r2_cleanup()
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, vault, net
AS $$
DECLARE
  v_secret TEXT;
  v_url TEXT;
  v_request_id BIGINT;
BEGIN
  SELECT decrypted_secret INTO v_secret
  FROM vault.decrypted_secrets
  WHERE name = 'r2_cleanup_cron_secret'
  LIMIT 1;

  IF COALESCE(TRIM(v_secret), '') = '' THEN
    RAISE NOTICE 'R2 cleanup skipped: vault secret r2_cleanup_cron_secret is missing.';
    RETURN NULL;
  END IF;

  SELECT decrypted_secret INTO v_url
  FROM vault.decrypted_secrets
  WHERE name = 'r2_cleanup_function_url'
  LIMIT 1;

  v_url := COALESCE(
    NULLIF(TRIM(v_url), ''),
    'https://lmbilqgougwqazkdsxaq.supabase.co/functions/v1/r2-presign'
  );

  SELECT net.http_post(
    url := v_url,
    body := jsonb_build_object('action', 'cleanup_expired_room_media'),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', TRIM(v_secret)
    ),
    timeout_milliseconds := 30000
  ) INTO v_request_id;

  RETURN v_request_id;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'R2 cleanup scheduling failed: %', SQLERRM;
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION private.invoke_r2_cleanup() FROM PUBLIC, anon, authenticated;

-- Expired proximity rooms are deleted by the r2-presign cleanup above, only
-- AFTER their R2 media is deleted. Keep this DB-only job for rate limits and
-- old connection requests, but do not prune rooms here.
CREATE OR REPLACE FUNCTION public.cleanup_stale_ephemeral_data()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  DELETE FROM public.connection_requests
  WHERE status <> 'pending'
    AND created_at < (NOW() - INTERVAL '30 days');

  DELETE FROM public.security_rate_limits
  WHERE window_started < (NOW() - INTERVAL '1 day');

  DELETE FROM public.auth_lookup_rate_limits
  WHERE window_started < (NOW() - INTERVAL '1 day');
END;
$$;

REVOKE ALL ON FUNCTION public.cleanup_stale_ephemeral_data() FROM PUBLIC, anon, authenticated;

-- Room media now uploads to `rooms/`. Keep `chats/` accepted for older room
-- images that were uploaded before the folder split.
CREATE OR REPLACE FUNCTION public.validate_room_message_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  IF char_length(COALESCE(NEW.text, '')) > 2000 THEN
    RAISE EXCEPTION 'Message text cannot exceed 2000 characters.';
  END IF;

  IF COALESCE(NEW.type, 'text') NOT IN ('text', 'image', 'voiceNote', 'voice_note', 'location') THEN
    RAISE EXCEPTION 'Invalid message type.';
  END IF;

  IF NEW.duration_seconds IS NOT NULL AND (NEW.duration_seconds < 0 OR NEW.duration_seconds > 600) THEN
    RAISE EXCEPTION 'Invalid room message duration_seconds.';
  END IF;

  IF NEW.media_url IS NOT NULL AND TRIM(NEW.media_url) <> '' THEN
    IF NOT public.is_valid_media_url(NEW.media_url, FALSE, 'rooms', NEW.sender_id)
       AND NOT public.is_valid_media_url(NEW.media_url, FALSE, 'chats', NEW.sender_id) THEN
      RAISE EXCEPTION 'Invalid or unauthorized room message media_url.';
    END IF;
  END IF;

  IF NEW.reply_to IS NOT NULL THEN
    IF jsonb_typeof(NEW.reply_to) <> 'object' OR pg_column_size(NEW.reply_to) > 1536 THEN
      RAISE EXCEPTION 'Invalid room message reply_to payload.';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_room_message_write ON public.proximity_room_messages;
CREATE TRIGGER trg_validate_room_message_write
  BEFORE INSERT OR UPDATE ON public.proximity_room_messages
  FOR EACH ROW EXECUTE FUNCTION public.validate_room_message_write();

REVOKE ALL ON FUNCTION public.validate_room_message_write() FROM PUBLIC, anon, authenticated;

-- Make sure the idempotent DB pruning job from the main schema also exists.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF NOT EXISTS (
      SELECT 1 FROM cron.job WHERE jobname = 'aroundu-cleanup-stale-ephemeral-data'
    ) THEN
      PERFORM cron.schedule(
        'aroundu-cleanup-stale-ephemeral-data',
        '17 */6 * * *',
        'SELECT public.cleanup_stale_ephemeral_data();'
      );
    END IF;
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_cron scheduling skipped: %', SQLERRM;
END $$;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron')
     AND EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_net') THEN
    IF NOT EXISTS (
      SELECT 1 FROM cron.job WHERE jobname = 'aroundu-cleanup-r2-room-media'
    ) THEN
      PERFORM cron.schedule(
        'aroundu-cleanup-r2-room-media',
        '43 */6 * * *',
        'SELECT private.invoke_r2_cleanup();'
      );
    END IF;
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_cron R2 cleanup scheduling skipped: %', SQLERRM;
END $$;
