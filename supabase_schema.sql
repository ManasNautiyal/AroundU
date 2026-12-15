-- ==============================================================================
-- AroundU Complete Supabase Database Schema, PostGIS Radar & Hardened RLS Rules
-- Run this script in the Supabase Dashboard -> SQL Editor -> New query -> Run
-- ==============================================================================

-- 1. Enable PostGIS Extension in extensions schema (Sub-millisecond Geo Queries)
CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;

-- 2. Users Table (Core Profiles)
CREATE TABLE IF NOT EXISTS public.users (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email TEXT,
  name TEXT NOT NULL DEFAULT '',
  age INT,
  bio TEXT DEFAULT '',
  gender TEXT DEFAULT 'other',
  interests TEXT[] DEFAULT '{}',
  photos TEXT[] DEFAULT '{}',
  profile_picture TEXT DEFAULT '',
  about_me TEXT DEFAULT '',
  prompt_question TEXT DEFAULT '',
  prompt_answer TEXT DEFAULT '',
  favorite_song TEXT DEFAULT '',
  favorite_movie TEXT DEFAULT '',
  favorite_food TEXT DEFAULT '',
  currently TEXT DEFAULT '',
  looking_for TEXT DEFAULT '',
  occupation TEXT DEFAULT '',
  is_profile_completed BOOLEAN DEFAULT FALSE,
  is_ghost_mode BOOLEAN DEFAULT FALSE,
  is_deleted BOOLEAN DEFAULT FALSE,
  is_banned BOOLEAN DEFAULT FALSE,
  discovery_radius DOUBLE PRECISION DEFAULT 5.0,
  is_email_verified BOOLEAN DEFAULT FALSE,
  is_admin BOOLEAN DEFAULT FALSE,
  likes_count INT DEFAULT 0,
  location GEOGRAPHY(POINT, 4326),
  last_active TIMESTAMPTZ DEFAULT NOW(),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.users ADD COLUMN IF NOT EXISTS is_banned BOOLEAN DEFAULT FALSE;
-- Profile-deck extras (also in supabase/migrations/20261215000000_profile_deck_extras.sql)
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS about_me TEXT DEFAULT '';
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS prompt_question TEXT DEFAULT '';
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS prompt_answer TEXT DEFAULT '';
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS favorite_song TEXT DEFAULT '';
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS favorite_movie TEXT DEFAULT '';
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS favorite_food TEXT DEFAULT '';
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS currently TEXT DEFAULT '';
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS looking_for TEXT DEFAULT '';
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS occupation TEXT DEFAULT '';
ALTER TABLE public.users DROP CONSTRAINT IF EXISTS users_looking_for_check;
ALTER TABLE public.users ADD CONSTRAINT users_looking_for_check CHECK (
  COALESCE(looking_for, '') IN (
    '', 'New friends', 'Good chat', 'Explore nearby', 'Events & hangouts',
    'Sports & games', 'Study together', 'Food spots', 'Just browsing'
  )
);
CREATE INDEX IF NOT EXISTS users_location_gist ON public.users USING GIST (location);
CREATE INDEX IF NOT EXISTS users_last_active_idx ON public.users (last_active DESC);
CREATE INDEX IF NOT EXISTS users_discoverable_location_gist
  ON public.users USING GIST (location)
  WHERE is_profile_completed = TRUE
    AND is_ghost_mode = FALSE
    AND is_deleted = FALSE
    AND COALESCE(is_banned, FALSE) = FALSE
    AND location IS NOT NULL;
CREATE INDEX IF NOT EXISTS users_discoverable_last_active_idx
  ON public.users (last_active DESC)
  WHERE is_profile_completed = TRUE
    AND is_ghost_mode = FALSE
    AND is_deleted = FALSE
    AND COALESCE(is_banned, FALSE) = FALSE;

-- 3. Blocks Table
CREATE TABLE IF NOT EXISTS public.blocks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  blocker_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  blocked_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(blocker_id, blocked_id)
);

CREATE INDEX IF NOT EXISTS idx_blocks_blocked_id ON public.blocks(blocked_id);

-- 4. Likes Table
CREATE TABLE IF NOT EXISTS public.likes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  sender_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  receiver_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(sender_id, receiver_id)
);

CREATE INDEX IF NOT EXISTS idx_likes_receiver_id ON public.likes(receiver_id);
CREATE INDEX IF NOT EXISTS idx_likes_sender_id ON public.likes(sender_id, created_at DESC);

-- 5. Connection Requests Table
CREATE TABLE IF NOT EXISTS public.connection_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  sender_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  receiver_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  intro_message TEXT DEFAULT '',
  status TEXT DEFAULT 'pending', -- pending, accepted, rejected
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(sender_id, receiver_id)
);

CREATE INDEX IF NOT EXISTS idx_connection_requests_receiver_id ON public.connection_requests(receiver_id);
CREATE INDEX IF NOT EXISTS idx_connection_requests_sender_status ON public.connection_requests(sender_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_connection_requests_receiver_status ON public.connection_requests(receiver_id, status, created_at DESC);

-- 6. Matches Table
CREATE TABLE IF NOT EXISTS public.matches (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user1_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  user2_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  last_message JSONB,
  user1_deleted_at TIMESTAMPTZ,
  user2_deleted_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(user1_id, user2_id)
);

ALTER TABLE public.matches ADD COLUMN IF NOT EXISTS user1_deleted_at TIMESTAMPTZ;
ALTER TABLE public.matches ADD COLUMN IF NOT EXISTS user2_deleted_at TIMESTAMPTZ;

CREATE INDEX IF NOT EXISTS idx_matches_user2_id ON public.matches(user2_id);
CREATE INDEX IF NOT EXISTS idx_matches_user1_created ON public.matches(user1_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_matches_user2_created ON public.matches(user2_id, created_at DESC);

CREATE UNIQUE INDEX IF NOT EXISTS unique_user_pairs_matches
  ON public.matches (LEAST(user1_id, user2_id), GREATEST(user1_id, user2_id));

-- 7. Messages Table
CREATE TABLE IF NOT EXISTS public.messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  match_id UUID NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  text TEXT NOT NULL,
  type TEXT DEFAULT 'text',
  media_url TEXT,
  duration_seconds INT,
  reply_to JSONB,
  is_read BOOLEAN DEFAULT FALSE,
  is_starred BOOLEAN DEFAULT FALSE,
  is_deleted BOOLEAN DEFAULT FALSE,
  reactions JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS is_deleted BOOLEAN DEFAULT FALSE;
CREATE INDEX IF NOT EXISTS messages_match_id_idx ON public.messages(match_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_messages_sender_id ON public.messages(sender_id);
CREATE INDEX IF NOT EXISTS idx_messages_match_unread ON public.messages(match_id) WHERE is_read = FALSE;

-- 8. Proximity Public Rooms Table
CREATE TABLE IF NOT EXISTS public.proximity_rooms (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  creator_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  topic TEXT DEFAULT '',
  is_global BOOLEAN DEFAULT FALSE,
  radius_in_meters DOUBLE PRECISION DEFAULT 500.0,
  location GEOGRAPHY(POINT, 4326),
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS proximity_rooms_location_gist ON public.proximity_rooms USING GIST (location);
CREATE INDEX IF NOT EXISTS idx_proximity_rooms_creator_id ON public.proximity_rooms(creator_id);
CREATE INDEX IF NOT EXISTS idx_proximity_rooms_created_at ON public.proximity_rooms(created_at DESC);

-- 9. Proximity Room Messages
CREATE TABLE IF NOT EXISTS public.proximity_room_messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id UUID NOT NULL REFERENCES public.proximity_rooms(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  text TEXT NOT NULL,
  type TEXT DEFAULT 'text',
  media_url TEXT,
  duration_seconds INT,
  reply_to JSONB,
  is_deleted BOOLEAN DEFAULT FALSE,
  reactions JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.proximity_room_messages ADD COLUMN IF NOT EXISTS type TEXT DEFAULT 'text';
ALTER TABLE public.proximity_room_messages ADD COLUMN IF NOT EXISTS media_url TEXT;
ALTER TABLE public.proximity_room_messages ADD COLUMN IF NOT EXISTS duration_seconds INT;
ALTER TABLE public.proximity_room_messages ADD COLUMN IF NOT EXISTS reply_to JSONB;
ALTER TABLE public.proximity_room_messages ADD COLUMN IF NOT EXISTS is_deleted BOOLEAN DEFAULT FALSE;
CREATE INDEX IF NOT EXISTS proximity_room_messages_room_idx ON public.proximity_room_messages(room_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_proximity_room_messages_sender_id ON public.proximity_room_messages(sender_id);

-- 10. Reports Table
CREATE TABLE IF NOT EXISTS public.reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  reporter_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  reported_user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  reason TEXT NOT NULL,
  details TEXT DEFAULT '',
  status TEXT DEFAULT 'pending',
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_reports_reported_user_id ON public.reports(reported_user_id);
CREATE INDEX IF NOT EXISTS idx_reports_reporter_id ON public.reports(reporter_id);
CREATE INDEX IF NOT EXISTS idx_reports_status_created_at ON public.reports(status, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS idx_reports_unique_pending
  ON public.reports (reporter_id, reported_user_id)
  WHERE status = 'pending';

-- 11. Security Rate Limits & Admin Audit Logs
CREATE TABLE IF NOT EXISTS public.admin_audit_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  admin_id UUID NOT NULL,
  action TEXT NOT NULL,
  target_user_id UUID,
  target_id TEXT,
  details JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW()
);
ALTER TABLE public.admin_audit_logs ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS public.security_rate_limits (
  rate_key TEXT PRIMARY KEY,
  window_started TIMESTAMPTZ NOT NULL,
  hit_count INT NOT NULL DEFAULT 1
);
ALTER TABLE public.security_rate_limits ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "No direct client access" ON public.security_rate_limits;
CREATE POLICY "No direct client access" ON public.security_rate_limits
  FOR ALL TO anon, authenticated
  USING (false)
  WITH CHECK (false);

CREATE TABLE IF NOT EXISTS public.auth_lookup_rate_limits (
  lookup_key TEXT PRIMARY KEY,
  window_started TIMESTAMPTZ NOT NULL,
  hit_count INT NOT NULL DEFAULT 1
);
ALTER TABLE public.auth_lookup_rate_limits ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "No direct client access" ON public.auth_lookup_rate_limits;
CREATE POLICY "No direct client access" ON public.auth_lookup_rate_limits
  FOR ALL TO anon, authenticated
  USING (false)
  WITH CHECK (false);

CREATE TABLE IF NOT EXISTS public.retained_moderation_reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  original_report_id UUID UNIQUE,
  original_reported_user_id UUID,
  reported_email_hash TEXT NOT NULL,
  reporter_id UUID,
  reason TEXT NOT NULL,
  details TEXT DEFAULT '',
  status TEXT NOT NULL,
  original_created_at TIMESTAMPTZ,
  archived_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_retained_reports_hash ON public.retained_moderation_reports(reported_email_hash);
ALTER TABLE public.retained_moderation_reports ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS public.retained_blocks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  blocker_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  blocked_email_hash TEXT NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(blocker_id, blocked_email_hash)
);
CREATE INDEX IF NOT EXISTS idx_retained_blocks_hash ON public.retained_blocks(blocked_email_hash);
ALTER TABLE public.retained_blocks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "No direct client access" ON public.retained_blocks;
CREATE POLICY "No direct client access" ON public.retained_blocks
  FOR ALL TO anon, authenticated
  USING (false)
  WITH CHECK (false);

-- ==============================================================================
-- Private Internal Schema & Security Helpers
-- ==============================================================================
-- Functions placed in `private` are not exposed via PostgREST `/rest/v1/rpc/*`.
CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon;
GRANT USAGE ON SCHEMA private TO authenticated, service_role;

-- Grant admin privileges via DB instead of hardcoded emails:
--   UPDATE public.users SET is_admin = TRUE WHERE LOWER(email) = '<admin-email>';
CREATE OR REPLACE FUNCTION private.is_admin_user()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth
AS $$
  SELECT (select auth.uid()) IS NOT NULL AND (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (select auth.uid())
        AND u.is_admin = TRUE
        AND COALESCE(u.is_deleted, FALSE) = FALSE
        AND COALESCE(u.is_banned, FALSE) = FALSE
    )
    OR (
      SELECT COALESCE((auth.jwt()->'app_metadata'->>'role'), '') = 'admin'
    )
  );
$$;

REVOKE ALL ON FUNCTION private.is_admin_user() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_admin_user() TO authenticated, service_role;

-- Public own-account admin status check for client/Edge Functions (SECURITY INVOKER:
-- caller can only inspect their own `public.users` row allowed by RLS).
CREATE OR REPLACE FUNCTION public.is_admin_user()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public, auth
AS $$
  SELECT (select auth.uid()) IS NOT NULL AND (
    EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = (select auth.uid())
        AND u.is_admin = TRUE
        AND COALESCE(u.is_deleted, FALSE) = FALSE
        AND COALESCE(u.is_banned, FALSE) = FALSE
    )
    OR (
      SELECT COALESCE((auth.jwt()->'app_metadata'->>'role'), '') = 'admin'
    )
  );
$$;

REVOKE ALL ON FUNCTION public.is_admin_user() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_admin_user() TO authenticated;

CREATE OR REPLACE FUNCTION private.is_active_user()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth
AS $$
  SELECT (select auth.uid()) IS NOT NULL AND EXISTS (
    SELECT 1
    FROM public.users u
    JOIN auth.users au ON au.id = u.id
    WHERE u.id = (select auth.uid())
      AND COALESCE(u.is_banned, FALSE) = FALSE
      AND COALESCE(u.is_deleted, FALSE) = FALSE
      AND au.email_confirmed_at IS NOT NULL
  );
$$;

REVOKE ALL ON FUNCTION private.is_active_user() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_active_user() TO authenticated, service_role;

DROP POLICY IF EXISTS "Admins can view retained reports" ON public.retained_moderation_reports;
CREATE POLICY "Admins can view retained reports" ON public.retained_moderation_reports
  FOR SELECT TO authenticated
  USING (private.is_admin_user() = true);

DROP POLICY IF EXISTS "No direct retained report writes" ON public.retained_moderation_reports;
CREATE POLICY "No direct retained report writes" ON public.retained_moderation_reports
  FOR INSERT TO anon, authenticated
  WITH CHECK (false);

CREATE OR REPLACE FUNCTION private.archive_safety_records_for_user(p_target_user_id UUID)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_email TEXT;
  v_email_hash TEXT;
BEGIN
  IF p_target_user_id IS NULL THEN
    RETURN;
  END IF;

  SELECT LOWER(TRIM(COALESCE(NULLIF(u.email, ''), NULLIF(au.email, ''), '')))
  INTO v_email
  FROM auth.users au
  LEFT JOIN public.users u ON u.id = au.id
  WHERE au.id = p_target_user_id
  LIMIT 1;

  IF COALESCE(v_email, '') = '' THEN
    SELECT LOWER(TRIM(COALESCE(email, '')))
    INTO v_email
    FROM public.users
    WHERE id = p_target_user_id
    LIMIT 1;
  END IF;

  IF COALESCE(v_email, '') = '' THEN
    RETURN;
  END IF;

  v_email_hash := encode(sha256(convert_to(v_email, 'UTF8')), 'hex');

  INSERT INTO public.retained_moderation_reports (
    original_report_id,
    original_reported_user_id,
    reported_email_hash,
    reporter_id,
    reason,
    details,
    status,
    original_created_at
  )
  SELECT
    r.id,
    r.reported_user_id,
    v_email_hash,
    r.reporter_id,
    r.reason,
    COALESCE(r.details, ''),
    COALESCE(r.status, 'pending'),
    r.created_at
  FROM public.reports r
  WHERE r.reported_user_id = p_target_user_id
    AND COALESCE(r.status, 'pending') <> 'dismissed'
  ON CONFLICT (original_report_id) DO NOTHING;

  INSERT INTO public.retained_blocks (blocker_id, blocked_email_hash, created_at)
  SELECT b.blocker_id, v_email_hash, COALESCE(b.created_at, NOW())
  FROM public.blocks b
  WHERE b.blocked_id = p_target_user_id
    AND b.blocker_id <> p_target_user_id
  ON CONFLICT (blocker_id, blocked_email_hash) DO NOTHING;
END;
$$;

REVOKE ALL ON FUNCTION private.archive_safety_records_for_user(UUID) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.restore_retained_blocks_for_user(
  p_user_id UUID,
  p_email TEXT
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_clean TEXT := LOWER(TRIM(COALESCE(p_email, '')));
  v_hash TEXT;
BEGIN
  IF p_user_id IS NULL OR v_clean = '' THEN
    RETURN;
  END IF;

  v_hash := encode(sha256(convert_to(v_clean, 'UTF8')), 'hex');

  INSERT INTO public.blocks (blocker_id, blocked_id, created_at)
  SELECT rb.blocker_id, p_user_id, COALESCE(rb.created_at, NOW())
  FROM public.retained_blocks rb
  WHERE rb.blocked_email_hash = v_hash
    AND rb.blocker_id <> p_user_id
    AND EXISTS (SELECT 1 FROM public.users u WHERE u.id = rb.blocker_id)
    AND EXISTS (SELECT 1 FROM public.users u WHERE u.id = p_user_id)
  ON CONFLICT (blocker_id, blocked_id) DO NOTHING;
END;
$$;

REVOKE ALL ON FUNCTION private.restore_retained_blocks_for_user(UUID, TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.consume_discovery_rate_limit(
  p_user_id UUID,
  p_action TEXT,
  p_max_hits INT DEFAULT 45,
  p_window_seconds INT DEFAULT 300
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_action TEXT := LOWER(TRIM(COALESCE(p_action, '')));
  v_max INT := LEAST(GREATEST(COALESCE(p_max_hits, 45), 1), 120);
  v_win_secs INT := LEAST(GREATEST(COALESCE(p_window_seconds, 300), 30), 3600);
  v_key TEXT;
  v_now TIMESTAMPTZ := NOW();
  v_window INTERVAL;
  v_count INT;
BEGIN
  IF p_user_id IS NULL OR v_action NOT IN ('nearby_users', 'nearby_rooms', 'profile_summary') THEN
    RETURN FALSE;
  END IF;

  v_key := 'u:' || p_user_id::text || ':q:' || v_action;
  v_window := make_interval(secs => v_win_secs);

  INSERT INTO public.security_rate_limits (rate_key, window_started, hit_count)
  VALUES (v_key, v_now, 1)
  ON CONFLICT (rate_key) DO UPDATE SET
    hit_count = CASE
      WHEN public.security_rate_limits.window_started < (v_now - v_window) THEN 1
      ELSE public.security_rate_limits.hit_count + 1
    END,
    window_started = CASE
      WHEN public.security_rate_limits.window_started < (v_now - v_window) THEN v_now
      ELSE public.security_rate_limits.window_started
    END
  RETURNING hit_count INTO v_count;

  RETURN v_count <= v_max;
END;
$$;

REVOKE ALL ON FUNCTION private.consume_discovery_rate_limit(UUID, TEXT, INT, INT) FROM PUBLIC, anon, authenticated;

-- Service-role-only rate limiter invoked exclusively by trusted Edge Functions (`r2-presign`).
DROP FUNCTION IF EXISTS public.consume_user_rate_limit(UUID, TEXT, INT, INT);
DROP FUNCTION IF EXISTS public.consume_user_rate_limit(UUID, TEXT, INT, INT, INT);
CREATE OR REPLACE FUNCTION public.consume_user_rate_limit(
  p_user_id UUID,
  p_action TEXT,
  p_max_hits INT DEFAULT 30,
  p_window_seconds INT DEFAULT 600,
  p_hits INT DEFAULT 1
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_action TEXT := LOWER(TRIM(COALESCE(p_action, '')));
  v_hits INT := LEAST(GREATEST(COALESCE(p_hits, 1), 1), 10);
  v_max INT;
  v_win_secs INT;
  v_key TEXT;
  v_now TIMESTAMPTZ := NOW();
  v_window INTERVAL;
  v_count INT;
BEGIN
  IF p_user_id IS NULL OR v_action NOT IN ('r2_upload', 'r2_delete') THEN
    RETURN FALSE;
  END IF;

  v_max := CASE WHEN v_action = 'r2_upload' THEN LEAST(GREATEST(COALESCE(p_max_hits, 30), 1), 30)
                ELSE LEAST(GREATEST(COALESCE(p_max_hits, 60), 1), 60) END;
  v_win_secs := LEAST(GREATEST(COALESCE(p_window_seconds, 600), 60), 3600);
  v_key := 'u:' || p_user_id::text || ':' || v_action;
  v_window := make_interval(secs => v_win_secs);

  INSERT INTO public.security_rate_limits (rate_key, window_started, hit_count)
  VALUES (v_key, v_now, v_hits)
  ON CONFLICT (rate_key) DO UPDATE SET
    hit_count = CASE
      WHEN public.security_rate_limits.window_started < (v_now - v_window) THEN v_hits
      ELSE public.security_rate_limits.hit_count + v_hits
    END,
    window_started = CASE
      WHEN public.security_rate_limits.window_started < (v_now - v_window) THEN v_now
      ELSE public.security_rate_limits.window_started
    END
  RETURNING hit_count INTO v_count;

  RETURN v_count <= v_max;
END;
$$;

REVOKE ALL ON FUNCTION public.consume_user_rate_limit(UUID, TEXT, INT, INT, INT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.consume_user_rate_limit(UUID, TEXT, INT, INT, INT) TO service_role;

CREATE OR REPLACE FUNCTION public.fuzz_geography_point(p_loc extensions.geography)
RETURNS extensions.geography
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public, extensions
AS $$
DECLARE
  v_lat DOUBLE PRECISION;
  v_lng DOUBLE PRECISION;
  v_step DOUBLE PRECISION := 0.00135;
  v_cos_lat DOUBLE PRECISION;
  v_lng_step DOUBLE PRECISION;
  v_fuzzed_lat DOUBLE PRECISION;
  v_fuzzed_lng DOUBLE PRECISION;
BEGIN
  IF p_loc IS NULL THEN
    RETURN NULL;
  END IF;

  v_lat := extensions.ST_Y(p_loc::extensions.geometry);
  v_lng := extensions.ST_X(p_loc::extensions.geometry);

  IF v_lat < -90.0 OR v_lat > 90.0 OR v_lng < -180.0 OR v_lng > 180.0 THEN
    RAISE EXCEPTION 'Invalid geographic coordinates.';
  END IF;

  v_fuzzed_lat := ROUND((v_lat / v_step)::numeric) * v_step;
  v_cos_lat := ABS(COS(RADIANS(v_lat)));
  v_lng_step := CASE WHEN v_cos_lat > 0.05 THEN (v_step / v_cos_lat) ELSE v_step END;
  v_fuzzed_lng := ROUND((v_lng / v_lng_step)::numeric) * v_lng_step;

  v_fuzzed_lat := LEAST(90.0, GREATEST(-90.0, v_fuzzed_lat));
  v_fuzzed_lng := LEAST(180.0, GREATEST(-180.0, v_fuzzed_lng));

  RETURN extensions.ST_SetSRID(
    extensions.ST_MakePoint(ROUND(v_fuzzed_lng::numeric, 6)::double precision, ROUND(v_fuzzed_lat::numeric, 6)::double precision),
    4326
  )::extensions.geography;
END;
$$;

REVOKE ALL ON FUNCTION public.fuzz_geography_point(extensions.geography) FROM PUBLIC, anon, authenticated;

-- Pinned R2 bucket host & Supabase project host (update regexes if migrating to a custom CDN domain).
CREATE OR REPLACE FUNCTION public.is_valid_media_url(
  p_url TEXT,
  p_allow_oauth_avatar BOOLEAN DEFAULT FALSE,
  p_expected_folder TEXT DEFAULT NULL,
  p_owner_id UUID DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_url TEXT := TRIM(COALESCE(p_url, ''));
  v_path TEXT;
BEGIN
  IF v_url = '' THEN
    RETURN TRUE;
  END IF;

  IF char_length(v_url) > 1024 OR v_url ~ '\s' OR position('..' in v_url) > 0 THEN
    RETURN FALSE;
  END IF;

  IF v_url ~* '^https://pub-3d6a6c8bdb6345febf47a6a91c927962\.r2\.dev/[^?#]+' THEN
    IF p_expected_folder IS NOT NULL AND p_owner_id IS NOT NULL THEN
      v_path := regexp_replace(v_url, '^https://[^/]+/', '');
      IF p_expected_folder = 'profile_or_post' THEN
        RETURN v_path LIKE ('profiles/' || p_owner_id::text || '/%')
            OR v_path LIKE ('posts/' || p_owner_id::text || '/%');
      END IF;
      RETURN v_path LIKE (p_expected_folder || '/' || p_owner_id::text || '/%');
    END IF;
    RETURN TRUE;
  END IF;

  IF v_url ~* '^https://lmbilqgougwqazkdsxaq\.supabase\.co/storage/v1/object/(public|sign)/avatars/[^?#]+' THEN
    IF p_expected_folder IS NOT NULL AND p_owner_id IS NOT NULL THEN
      v_path := regexp_replace(v_url, '^https://[^/]+/storage/v1/object/(public|sign)/avatars/', '');
      IF p_expected_folder = 'profile_or_post' THEN
        RETURN v_path LIKE ('profiles/' || p_owner_id::text || '/%')
            OR v_path LIKE ('posts/' || p_owner_id::text || '/%')
            OR v_path LIKE (p_owner_id::text || '/%');
      END IF;
      RETURN v_path LIKE (p_expected_folder || '/' || p_owner_id::text || '/%')
          OR v_path LIKE (p_owner_id::text || '/%');
    END IF;
    RETURN TRUE;
  END IF;

  -- p_allow_oauth_avatar is retained only for signature compatibility with
  -- existing callers and is ignored: OAuth provider photos (Google/Apple
  -- avatars) are never accepted as AroundU profile/post media.

  RETURN FALSE;
END;
$$;

REVOKE ALL ON FUNCTION public.is_valid_media_url(TEXT, BOOLEAN, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_valid_media_url(TEXT, BOOLEAN, TEXT, UUID) TO authenticated;

CREATE OR REPLACE FUNCTION private.is_user_in_room_range(p_room_id UUID, p_user_id UUID)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.proximity_rooms r
    WHERE r.id = p_room_id
      AND p_user_id IS NOT NULL
      AND p_user_id = (select auth.uid())
      AND NOT EXISTS (
        SELECT 1 FROM public.users cu
        WHERE cu.id = r.creator_id
          AND (
            COALESCE(cu.is_deleted, FALSE) = TRUE
            OR COALESCE(cu.is_banned, FALSE) = TRUE
            OR (COALESCE(r.is_global, FALSE) = FALSE AND r.creator_id <> p_user_id AND COALESCE(cu.is_ghost_mode, FALSE) = TRUE)
          )
      )
      AND NOT EXISTS (
        SELECT 1 FROM public.blocks b
        WHERE (b.blocker_id = p_user_id AND b.blocked_id = r.creator_id)
           OR (b.blocker_id = r.creator_id AND b.blocked_id = p_user_id)
      )
      AND (
        r.is_global = TRUE
        OR r.creator_id = p_user_id
        OR EXISTS (
          SELECT 1 FROM public.users u
          WHERE u.id = p_user_id
            AND COALESCE(u.is_ghost_mode, FALSE) = FALSE
            AND u.location IS NOT NULL
            AND r.location IS NOT NULL
            AND extensions.ST_DWithin(
              u.location,
              r.location,
              COALESCE(r.radius_in_meters, 500.0) + 350.0
            )
        )
      )
  );
$$;

REVOKE ALL ON FUNCTION private.is_user_in_room_range(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_user_in_room_range(UUID, UUID) TO authenticated, service_role;

-- ==============================================================================
-- High-Performance PostGIS Radar Functions
-- ==============================================================================
DROP FUNCTION IF EXISTS get_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, UUID);
CREATE OR REPLACE FUNCTION get_nearby_users(
  lat DOUBLE PRECISION,
  lng DOUBLE PRECISION,
  radius_in_km DOUBLE PRECISION,
  requesting_user_id UUID
)
RETURNS TABLE (
  id UUID,
  name TEXT,
  age INT,
  bio TEXT,
  gender TEXT,
  interests TEXT[],
  photos TEXT[],
  profile_picture TEXT,
  likes_count INT,
  lat_val DOUBLE PRECISION,
  lng_val DOUBLE PRECISION,
  distance_meters DOUBLE PRECISION,
  last_active TIMESTAMPTZ,
  about_me TEXT,
  prompt_question TEXT,
  prompt_answer TEXT,
  favorite_song TEXT,
  favorite_movie TEXT,
  favorite_food TEXT,
  currently TEXT,
  looking_for TEXT,
  occupation TEXT
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, auth, extensions, private
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_radius_km DOUBLE PRECISION := LEAST(GREATEST(COALESCE(radius_in_km, 1.0), 0.1), 5.0);
  v_req_point extensions.geography;
  v_self_loc extensions.geography;
  v_anchor extensions.geography;
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() THEN
    RETURN;
  END IF;
  IF requesting_user_id IS NOT NULL AND requesting_user_id <> v_uid THEN
    RAISE EXCEPTION 'Unauthorized: requesting_user_id mismatch.';
  END IF;

  IF NOT private.consume_discovery_rate_limit(v_uid, 'nearby_users', 45, 300) THEN
    RAISE EXCEPTION 'Rate limit exceeded. Please wait before refreshing nearby radar.';
  END IF;

  v_req_point := extensions.ST_SetSRID(extensions.ST_MakePoint(lng, lat), 4326)::extensions.geography;

  SELECT u.location INTO v_self_loc
  FROM public.users u
  WHERE u.id = v_uid
  LIMIT 1;

  -- Prevent arbitrary remote coordinate scraping when user has an established server location
  IF v_self_loc IS NOT NULL AND extensions.ST_Distance(v_self_loc, v_req_point) > 2500.0 THEN
    v_anchor := v_self_loc;
  ELSE
    v_anchor := v_req_point;
  END IF;

  RETURN QUERY
  SELECT
    u.id,
    u.name,
    u.age,
    u.bio,
    u.gender,
    u.interests,
    u.photos,
    u.profile_picture,
    COALESCE(u.likes_count, 0) AS likes_count,
    extensions.ST_Y(u.location::extensions.geometry) AS lat_val,
    extensions.ST_X(u.location::extensions.geometry) AS lng_val,
    extensions.ST_Distance(u.location, v_anchor) AS distance_meters,
    u.last_active,
    COALESCE(u.about_me, '') AS about_me,
    COALESCE(u.prompt_question, '') AS prompt_question,
    COALESCE(u.prompt_answer, '') AS prompt_answer,
    COALESCE(u.favorite_song, '') AS favorite_song,
    COALESCE(u.favorite_movie, '') AS favorite_movie,
    COALESCE(u.favorite_food, '') AS favorite_food,
    COALESCE(u.currently, '') AS currently,
    COALESCE(u.looking_for, '') AS looking_for,
    COALESCE(u.occupation, '') AS occupation
  FROM public.users u
  WHERE u.id <> v_uid
    AND u.is_profile_completed = TRUE
    AND TRIM(COALESCE(u.profile_picture, '')) <> ''
    AND COALESCE(cardinality(u.photos), 0) >= 2
    AND u.photos[1] = u.profile_picture
    AND TRIM(u.name) <> ''
    AND u.is_ghost_mode = FALSE
    AND u.is_deleted = FALSE
    AND COALESCE(u.is_banned, FALSE) = FALSE
    AND u.location IS NOT NULL
    AND u.last_active > (NOW() - INTERVAL '30 days')
    AND extensions.ST_DWithin(u.location, v_anchor, v_radius_km * 1000.0)
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = v_uid AND b.blocked_id = u.id)
         OR (b.blocker_id = u.id AND b.blocked_id = v_uid)
    )
  ORDER BY distance_meters ASC
  LIMIT 100;
END;
$$;

REVOKE ALL ON FUNCTION public.get_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, UUID) TO authenticated;

DROP FUNCTION IF EXISTS get_nearby_proximity_rooms(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION);
CREATE OR REPLACE FUNCTION get_nearby_proximity_rooms(
  lat DOUBLE PRECISION,
  lng DOUBLE PRECISION,
  radius_meters DOUBLE PRECISION DEFAULT 5000.0
)
RETURNS TABLE (
  id UUID,
  creator_id UUID,
  title TEXT,
  topic TEXT,
  is_global BOOLEAN,
  radius_in_meters DOUBLE PRECISION,
  lat_val DOUBLE PRECISION,
  lng_val DOUBLE PRECISION,
  distance_meters DOUBLE PRECISION,
  created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, auth, extensions, private
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_cap_m DOUBLE PRECISION := LEAST(GREATEST(COALESCE(radius_meters, 5000.0), 50.0), 5000.0);
  v_req_point extensions.geography;
  v_self_loc extensions.geography;
  v_anchor extensions.geography;
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() THEN
    RETURN;
  END IF;

  IF NOT private.consume_discovery_rate_limit(v_uid, 'nearby_rooms', 45, 300) THEN
    RAISE EXCEPTION 'Rate limit exceeded. Please wait before refreshing nearby rooms.';
  END IF;

  v_req_point := extensions.ST_SetSRID(extensions.ST_MakePoint(lng, lat), 4326)::extensions.geography;

  SELECT u.location INTO v_self_loc
  FROM public.users u
  WHERE u.id = v_uid
  LIMIT 1;

  IF v_self_loc IS NOT NULL AND extensions.ST_Distance(v_self_loc, v_req_point) > 2500.0 THEN
    v_anchor := v_self_loc;
  ELSE
    v_anchor := v_req_point;
  END IF;

  RETURN QUERY
  SELECT
    r.id,
    r.creator_id,
    r.title,
    r.topic,
    r.is_global,
    COALESCE(r.radius_in_meters, 500.0) AS radius_in_meters,
    extensions.ST_Y(r.location::extensions.geometry) AS lat_val,
    extensions.ST_X(r.location::extensions.geometry) AS lng_val,
    CASE
      WHEN r.location IS NOT NULL THEN extensions.ST_Distance(r.location, v_anchor)
      ELSE 0.0
    END AS distance_meters,
    r.created_at
  FROM public.proximity_rooms r
  WHERE (
      r.is_global = TRUE
      OR (
        r.location IS NOT NULL
        AND extensions.ST_DWithin(
          r.location,
          v_anchor,
          LEAST(v_cap_m, COALESCE(r.radius_in_meters, 500.0) + 350.0)
        )
      )
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = r.creator_id
        AND (
          COALESCE(u.is_deleted, FALSE) = TRUE
          OR COALESCE(u.is_banned, FALSE) = TRUE
          OR (COALESCE(r.is_global, FALSE) = FALSE AND r.creator_id <> v_uid AND COALESCE(u.is_ghost_mode, FALSE) = TRUE)
        )
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = v_uid AND b.blocked_id = r.creator_id)
         OR (b.blocker_id = r.creator_id AND b.blocked_id = v_uid)
    )
  ORDER BY distance_meters ASC
  LIMIT 50;
END;
$$;

REVOKE ALL ON FUNCTION public.get_nearby_proximity_rooms(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_nearby_proximity_rooms(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION) TO authenticated;

-- ==============================================================================
-- Atomic Account Deletion & Provider Conflict Prevention RPCs
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.delete_user_account()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  calling_user_id UUID;
BEGIN
  calling_user_id := (select auth.uid());
  IF calling_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.id = calling_user_id AND COALESCE(u.is_banned, FALSE) = TRUE
  ) THEN
    RAISE EXCEPTION 'Restricted accounts cannot self-delete.';
  END IF;

  PERFORM private.archive_safety_records_for_user(calling_user_id);

  DELETE FROM public.reports
  WHERE reporter_id = calling_user_id OR reported_user_id = calling_user_id;

  DELETE FROM public.proximity_room_messages
  WHERE sender_id = calling_user_id;

  DELETE FROM public.proximity_rooms
  WHERE creator_id = calling_user_id;

  DELETE FROM public.messages
  WHERE sender_id = calling_user_id;

  DELETE FROM public.matches
  WHERE user1_id = calling_user_id OR user2_id = calling_user_id;

  DELETE FROM public.connection_requests
  WHERE sender_id = calling_user_id OR receiver_id = calling_user_id;

  DELETE FROM public.likes
  WHERE sender_id = calling_user_id OR receiver_id = calling_user_id;

  DELETE FROM public.blocks
  WHERE blocker_id = calling_user_id OR blocked_id = calling_user_id;

  DELETE FROM public.security_rate_limits
  WHERE rate_key LIKE ('%:' || calling_user_id::text);

  DELETE FROM public.users
  WHERE id = calling_user_id;

  DELETE FROM auth.users
  WHERE id = calling_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.delete_user_account() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_user_account() TO authenticated;

CREATE OR REPLACE FUNCTION public.get_auth_provider_for_email(lookup_email TEXT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_clean TEXT := LOWER(TRIM(COALESCE(lookup_email, '')));
  v_now TIMESTAMPTZ := NOW();
  v_hits INT;
  found_provider TEXT;
  target_id UUID;
  first_provider TEXT;
BEGIN
  IF v_clean = '' OR char_length(v_clean) > 254 THEN
    RETURN NULL;
  END IF;

  INSERT INTO public.auth_lookup_rate_limits (lookup_key, window_started, hit_count)
  VALUES (v_clean, v_now, 1)
  ON CONFLICT (lookup_key) DO UPDATE SET
    hit_count = CASE
      WHEN public.auth_lookup_rate_limits.window_started < (v_now - INTERVAL '15 minutes') THEN 1
      ELSE public.auth_lookup_rate_limits.hit_count + 1
    END,
    window_started = CASE
      WHEN public.auth_lookup_rate_limits.window_started < (v_now - INTERVAL '15 minutes') THEN v_now
      ELSE public.auth_lookup_rate_limits.window_started
    END
  RETURNING hit_count INTO v_hits;

  IF v_hits > 5 THEN
    RETURN NULL;
  END IF;

  SELECT id, (raw_app_meta_data->>'provider')
  INTO target_id, found_provider
  FROM auth.users
  WHERE LOWER(email) = v_clean
  LIMIT 1;

  IF target_id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT provider INTO first_provider
  FROM auth.identities
  WHERE user_id = target_id
  ORDER BY created_at ASC
  LIMIT 1;

  IF first_provider IS NOT NULL AND first_provider <> '' THEN
    found_provider := first_provider;
  END IF;

  -- Only return OAuth providers so unauthenticated callers cannot enumerate email-password accounts.
  IF found_provider ILIKE '%google%' THEN
    RETURN 'google';
  ELSIF found_provider ILIKE '%apple%' THEN
    RETURN 'apple';
  END IF;

  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.get_auth_provider_for_email(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_auth_provider_for_email(TEXT) TO anon, authenticated;

-- ==============================================================================
-- Atomic Social & Chat RPCs
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.accept_connection_request(p_request_id UUID)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  req RECORD;
  v_uid UUID := (select auth.uid());
  v_u1 UUID;
  v_u2 UUID;
  v_match_id UUID;
  v_intro TEXT;
  v_msg_ts TIMESTAMPTZ;
  v_u1_del TIMESTAMPTZ;
  v_u2_del TIMESTAMPTZ;
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() THEN
    RAISE EXCEPTION 'Account is restricted or inactive.';
  END IF;

  SELECT * INTO req
  FROM public.connection_requests
  WHERE id = p_request_id
    AND receiver_id = v_uid
    AND status = 'pending'
  FOR UPDATE;

  IF req IS NULL THEN
    RAISE EXCEPTION 'Connection request not found or unauthorized.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = v_uid AND b.blocked_id = req.sender_id)
       OR (b.blocker_id = req.sender_id AND b.blocked_id = v_uid)
  ) THEN
    RAISE EXCEPTION 'Cannot connect with blocked user.';
  END IF;

  IF req.sender_id < req.receiver_id THEN
    v_u1 := req.sender_id;
    v_u2 := req.receiver_id;
  ELSE
    v_u1 := req.receiver_id;
    v_u2 := req.sender_id;
  END IF;

  -- Serialize concurrent match + intro creation for this user pair (e.g. mutual sends)
  PERFORM pg_advisory_xact_lock(hashtext(v_u1::text), hashtext(v_u2::text));

  v_intro := COALESCE(NULLIF(TRIM(req.intro_message), ''), 'Connected!');

  SELECT id, user1_deleted_at, user2_deleted_at
  INTO v_match_id, v_u1_del, v_u2_del
  FROM public.matches
  WHERE (user1_id = v_u1 AND user2_id = v_u2)
     OR (user1_id = v_u2 AND user2_id = v_u1)
  LIMIT 1
  FOR UPDATE;

  v_msg_ts := GREATEST(
    NOW(),
    COALESCE(v_u1_del, '-infinity'::timestamptz) + INTERVAL '1 millisecond',
    COALESCE(v_u2_del, '-infinity'::timestamptz) + INTERVAL '1 millisecond'
  );

  PERFORM set_config('app.bypass_match_check', 'true', true);

  IF v_match_id IS NULL THEN
    INSERT INTO public.matches (user1_id, user2_id, last_message, created_at)
    VALUES (
      v_u1,
      v_u2,
      jsonb_build_object(
        'text', v_intro,
        'sender_id', req.sender_id,
        'created_at', v_msg_ts,
        'is_read', false,
        'type', 'text'
      ),
      v_msg_ts
    )
    ON CONFLICT (user1_id, user2_id) DO UPDATE SET
      last_message = EXCLUDED.last_message
    RETURNING id INTO v_match_id;
  ELSE
    UPDATE public.matches
    SET last_message = jsonb_build_object(
      'text', v_intro,
      'sender_id', req.sender_id,
      'created_at', v_msg_ts,
      'is_read', false,
      'type', 'text'
    )
    WHERE id = v_match_id;
  END IF;

  DELETE FROM public.connection_requests
  WHERE id = p_request_id
     OR (sender_id = v_uid AND receiver_id = req.sender_id);

  IF NOT EXISTS (
    SELECT 1
    FROM public.messages m
    WHERE m.match_id = v_match_id
      AND m.sender_id = req.sender_id
      AND m.text = v_intro
      AND m.created_at >= v_msg_ts - INTERVAL '1 minute'
  ) THEN
    INSERT INTO public.messages (match_id, sender_id, text, type, is_read, created_at)
    VALUES (
      v_match_id,
      req.sender_id,
      v_intro,
      'text',
      false,
      v_msg_ts
    );
  END IF;

  PERFORM set_config('app.bypass_match_check', '', true);

  RETURN v_match_id;
END;
$$;

REVOKE ALL ON FUNCTION public.accept_connection_request(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_connection_request(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.block_user_safe(p_blocked_id UUID)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() THEN
    RAISE EXCEPTION 'Unauthorized or account restricted.';
  END IF;
  IF p_blocked_id IS NULL OR p_blocked_id = v_uid THEN
    RAISE EXCEPTION 'Invalid blocked user ID.';
  END IF;

  INSERT INTO public.blocks (blocker_id, blocked_id, created_at)
  VALUES (v_uid, p_blocked_id, NOW())
  ON CONFLICT (blocker_id, blocked_id) DO NOTHING;
END;
$$;

REVOKE ALL ON FUNCTION public.block_user_safe(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.block_user_safe(UUID) TO authenticated;

-- ==============================================================================
-- Validation, Fuzzing, Sensitive Column & Immutability Triggers
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.protect_user_sensitive_columns()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  caller_is_admin BOOLEAN;
BEGIN
  IF (select auth.uid()) IS NULL THEN
    RETURN NEW;
  END IF;

  caller_is_admin := private.is_admin_user();

  IF caller_is_admin IS NOT TRUE THEN
    IF TG_OP = 'INSERT' THEN
      IF COALESCE(NEW.is_admin, FALSE) IS TRUE THEN
        RAISE EXCEPTION 'Unauthorized: Non-admin users cannot set is_admin status.';
      END IF;

      IF COALESCE(NEW.is_banned, FALSE) IS TRUE THEN
        RAISE EXCEPTION 'Unauthorized: Non-admin users cannot set ban status.';
      END IF;

      IF COALESCE(NEW.is_deleted, FALSE) IS TRUE THEN
        RAISE EXCEPTION 'Unauthorized: Non-admin users cannot insert deleted status.';
      END IF;

      IF COALESCE(NEW.is_email_verified, FALSE) IS TRUE THEN
        IF NOT EXISTS (
          SELECT 1 FROM auth.users au
          WHERE au.id = NEW.id AND au.email_confirmed_at IS NOT NULL
        ) THEN
          RAISE EXCEPTION 'Unauthorized: Non-admin users cannot alter is_email_verified directly.';
        END IF;
      END IF;

      IF COALESCE(NEW.likes_count, 0) <> 0 THEN
        NEW.likes_count := 0;
      END IF;

      SELECT LOWER(au.email) INTO NEW.email
      FROM auth.users au
      WHERE au.id = NEW.id
      LIMIT 1;
    ELSE
      IF NEW.email IS DISTINCT FROM OLD.email THEN
        IF NOT (
          pg_trigger_depth() > 1
          AND current_setting('app.bypass_sensitive_check', true) = 'true'
        ) THEN
          IF NEW.email IS NULL THEN
            NEW.email := OLD.email;
          ELSIF LOWER(TRIM(NEW.email)) IS DISTINCT FROM (
            SELECT LOWER(TRIM(COALESCE(au.email, '')))
            FROM auth.users au
            WHERE au.id = OLD.id
            LIMIT 1
          ) THEN
            RAISE EXCEPTION 'Unauthorized: Email cannot be altered directly.';
          END IF;
        END IF;
      END IF;

      IF NEW.is_admin IS DISTINCT FROM OLD.is_admin THEN
        RAISE EXCEPTION 'Unauthorized: Non-admin users cannot alter is_admin status.';
      END IF;

      IF NEW.is_email_verified IS DISTINCT FROM OLD.is_email_verified THEN
        IF NOT (
          pg_trigger_depth() > 1
          AND current_setting('app.bypass_sensitive_check', true) = 'true'
        ) THEN
          RAISE EXCEPTION 'Unauthorized: Non-admin users cannot alter is_email_verified directly.';
        END IF;
      END IF;

      IF NEW.is_banned IS DISTINCT FROM OLD.is_banned THEN
        RAISE EXCEPTION 'Unauthorized: Non-admin users cannot alter ban status.';
      END IF;

      IF OLD.is_deleted IS TRUE AND NEW.is_deleted IS DISTINCT FROM OLD.is_deleted THEN
        RAISE EXCEPTION 'Unauthorized: Non-admin users cannot reactivate a deleted or banned account.';
      END IF;

      IF NEW.likes_count IS DISTINCT FROM OLD.likes_count THEN
        IF NOT (
          pg_trigger_depth() > 1
          AND current_setting('app.bypass_sensitive_check', true) = 'true'
        ) THEN
          RAISE EXCEPTION 'Unauthorized: likes_count is managed automatically by the server.';
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_user_sensitive_columns ON public.users;
CREATE TRIGGER trg_protect_user_sensitive_columns
  BEFORE INSERT OR UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.protect_user_sensitive_columns();

REVOKE ALL ON FUNCTION public.protect_user_sensitive_columns() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.validate_user_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_photo TEXT;
BEGIN
  IF COALESCE(NEW.is_ghost_mode, FALSE) = TRUE THEN
    NEW.location := NULL;
  ELSIF NEW.location IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.location IS DISTINCT FROM OLD.location) THEN
    NEW.location := public.fuzz_geography_point(NEW.location);
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.age IS DISTINCT FROM OLD.age) AND NEW.age IS NOT NULL THEN
    IF NEW.age < 13 OR NEW.age > 100 THEN
      RAISE EXCEPTION 'Age must be between 13 and 100.';
    END IF;
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.name IS DISTINCT FROM OLD.name)
     AND char_length(COALESCE(NEW.name, '')) > 100 THEN
    RAISE EXCEPTION 'Name exceeds maximum allowed length.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.bio IS DISTINCT FROM OLD.bio)
     AND char_length(COALESCE(NEW.bio, '')) > 150 THEN
    RAISE EXCEPTION 'Bio cannot exceed 150 characters.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.gender IS DISTINCT FROM OLD.gender)
     AND char_length(COALESCE(NEW.gender, '')) > 40 THEN
    RAISE EXCEPTION 'Gender exceeds maximum allowed length.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.photos IS DISTINCT FROM OLD.photos)
     AND COALESCE(cardinality(NEW.photos), 0) > 10 THEN
    RAISE EXCEPTION 'Too many profile photos.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.interests IS DISTINCT FROM OLD.interests) THEN
    IF COALESCE(cardinality(NEW.interests), 0) > 25 THEN
      RAISE EXCEPTION 'Too many interests.';
    END IF;
    IF NEW.interests IS NOT NULL AND EXISTS (
      SELECT 1 FROM unnest(NEW.interests) AS tag
      WHERE char_length(COALESCE(tag, '')) > 50
    ) THEN
      RAISE EXCEPTION 'Interest tag exceeds maximum allowed length.';
    END IF;
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.discovery_radius IS DISTINCT FROM OLD.discovery_radius)
     AND NEW.discovery_radius IS NOT NULL
     AND (NEW.discovery_radius < 0.1 OR NEW.discovery_radius > 50.0) THEN
    RAISE EXCEPTION 'Discovery radius out of allowed bounds.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.profile_picture IS DISTINCT FROM OLD.profile_picture)
     AND NEW.profile_picture IS NOT NULL
     AND TRIM(NEW.profile_picture) <> '' THEN
    IF NOT public.is_valid_media_url(NEW.profile_picture, TRUE, 'profiles', NEW.id) THEN
      RAISE EXCEPTION 'Invalid or untrusted profile_picture URL.';
    END IF;
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.photos IS DISTINCT FROM OLD.photos)
     AND NEW.photos IS NOT NULL THEN
    FOREACH v_photo IN ARRAY NEW.photos LOOP
      IF TRIM(COALESCE(v_photo, '')) <> '' THEN
        IF NOT public.is_valid_media_url(v_photo, TRUE, 'profile_or_post', NEW.id) THEN
          RAISE EXCEPTION 'Invalid or untrusted photo URL.';
        END IF;
      END IF;
    END LOOP;
  END IF;

  -- Profile-deck extras length limits (mirrored in UserRepository).
  IF (TG_OP = 'INSERT' OR NEW.about_me IS DISTINCT FROM OLD.about_me)
     AND char_length(COALESCE(NEW.about_me, '')) > 400 THEN
    RAISE EXCEPTION 'About me cannot exceed 400 characters.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.prompt_question IS DISTINCT FROM OLD.prompt_question)
     AND char_length(COALESCE(NEW.prompt_question, '')) > 80 THEN
    RAISE EXCEPTION 'Prompt cannot exceed 80 characters.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.prompt_answer IS DISTINCT FROM OLD.prompt_answer)
     AND char_length(COALESCE(NEW.prompt_answer, '')) > 160 THEN
    RAISE EXCEPTION 'Prompt answer cannot exceed 160 characters.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.favorite_song IS DISTINCT FROM OLD.favorite_song)
     AND char_length(COALESCE(NEW.favorite_song, '')) > 60 THEN
    RAISE EXCEPTION 'Favorite song cannot exceed 60 characters.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.favorite_movie IS DISTINCT FROM OLD.favorite_movie)
     AND char_length(COALESCE(NEW.favorite_movie, '')) > 60 THEN
    RAISE EXCEPTION 'Favorite movie or show cannot exceed 60 characters.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.favorite_food IS DISTINCT FROM OLD.favorite_food)
     AND char_length(COALESCE(NEW.favorite_food, '')) > 60 THEN
    RAISE EXCEPTION 'Favorite food cannot exceed 60 characters.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.currently IS DISTINCT FROM OLD.currently)
     AND char_length(COALESCE(NEW.currently, '')) > 80 THEN
    RAISE EXCEPTION 'Currently cannot exceed 80 characters.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.looking_for IS DISTINCT FROM OLD.looking_for)
     AND char_length(COALESCE(NEW.looking_for, '')) > 40 THEN
    RAISE EXCEPTION 'Looking for cannot exceed 40 characters.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.occupation IS DISTINCT FROM OLD.occupation)
     AND char_length(COALESCE(NEW.occupation, '')) > 60 THEN
    RAISE EXCEPTION 'Occupation cannot exceed 60 characters.';
  END IF;

  -- Mandatory pictures for a completed profile: a non-empty, user-chosen
  -- profile_picture plus at least one photo. `photos` is always
  -- [profile_picture, photo, ...] — there is no default profile picture
  -- and no empty slot-0 sentinel. Deleted/scrubbed accounts are exempt.
  IF COALESCE(NEW.is_profile_completed, FALSE) = TRUE
     AND COALESCE(NEW.is_deleted, FALSE) = FALSE THEN
    IF TRIM(COALESCE(NEW.profile_picture, '')) = '' THEN
      RAISE EXCEPTION 'A profile picture is required to complete your profile.';
    END IF;
    IF COALESCE(cardinality(NEW.photos), 0) < 2 THEN
      RAISE EXCEPTION 'At least one photo is required in addition to your profile picture.';
    END IF;
    IF NEW.photos[1] IS DISTINCT FROM NEW.profile_picture THEN
      RAISE EXCEPTION 'Profile photos must start with the profile picture.';
    END IF;
    IF EXISTS (
      SELECT 1 FROM unnest(NEW.photos) AS entry(value)
      WHERE TRIM(COALESCE(entry.value, '')) = ''
    ) THEN
      RAISE EXCEPTION 'Profile photos cannot be empty.';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_user_write ON public.users;
CREATE TRIGGER trg_validate_user_write
  BEFORE INSERT OR UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.validate_user_write();

REVOKE ALL ON FUNCTION public.validate_user_write() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.sync_likes_count()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  PERFORM set_config('app.bypass_sensitive_check', 'true', true);
  IF TG_OP = 'INSERT' THEN
    UPDATE public.users SET likes_count = COALESCE(likes_count, 0) + 1 WHERE id = NEW.receiver_id;
    PERFORM set_config('app.bypass_sensitive_check', '', true);
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    UPDATE public.users SET likes_count = GREATEST(0, COALESCE(likes_count, 0) - 1) WHERE id = OLD.receiver_id;
    PERFORM set_config('app.bypass_sensitive_check', '', true);
    RETURN OLD;
  END IF;
  PERFORM set_config('app.bypass_sensitive_check', '', true);
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_likes_count ON public.likes;
CREATE TRIGGER trg_sync_likes_count
  AFTER INSERT OR DELETE ON public.likes
  FOR EACH ROW EXECUTE FUNCTION public.sync_likes_count();

REVOKE ALL ON FUNCTION public.sync_likes_count() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.validate_proximity_room_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
BEGIN
  IF NEW.location IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.location IS DISTINCT FROM OLD.location) THEN
    NEW.location := public.fuzz_geography_point(NEW.location);
  END IF;

  IF TG_OP = 'INSERT' OR NEW.title IS DISTINCT FROM OLD.title THEN
    NEW.title := TRIM(COALESCE(NEW.title, ''));
    IF char_length(NEW.title) < 1 OR char_length(NEW.title) > 50 THEN
      RAISE EXCEPTION 'Room title must be between 1 and 50 characters.';
    END IF;
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.topic IS DISTINCT FROM OLD.topic)
     AND char_length(COALESCE(NEW.topic, '')) > 200 THEN
    RAISE EXCEPTION 'Room topic exceeds maximum length.';
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.radius_in_meters IS DISTINCT FROM OLD.radius_in_meters)
     AND NEW.radius_in_meters IS NOT NULL
     AND (NEW.radius_in_meters < 50.0 OR NEW.radius_in_meters > 5000.0) THEN
    RAISE EXCEPTION 'Room radius out of allowed range (50m-5000m).';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_proximity_room_write ON public.proximity_rooms;
CREATE TRIGGER trg_validate_proximity_room_write
  BEFORE INSERT OR UPDATE ON public.proximity_rooms
  FOR EACH ROW EXECUTE FUNCTION public.validate_proximity_room_write();

REVOKE ALL ON FUNCTION public.validate_proximity_room_write() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.delete_out_of_range_creator_rooms()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF NEW.location IS NULL THEN
    RETURN NEW;
  END IF;

  DELETE FROM public.proximity_rooms
  WHERE creator_id = NEW.id
    AND COALESCE(is_global, FALSE) = FALSE
    AND location IS NOT NULL
    AND NOT extensions.ST_DWithin(
      location,
      NEW.location,
      COALESCE(radius_in_meters, 500.0) + 150.0
    );

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_delete_out_of_range_creator_rooms ON public.users;
CREATE TRIGGER trg_delete_out_of_range_creator_rooms
  AFTER UPDATE OF location ON public.users
  FOR EACH ROW
  WHEN (NEW.location IS NOT NULL AND NEW.location IS DISTINCT FROM OLD.location)
  EXECUTE FUNCTION public.delete_out_of_range_creator_rooms();

REVOKE ALL ON FUNCTION public.delete_out_of_range_creator_rooms() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.validate_direct_message_write()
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
    RAISE EXCEPTION 'Invalid message duration_seconds.';
  END IF;

  IF NEW.media_url IS NOT NULL AND TRIM(NEW.media_url) <> '' THEN
    IF NOT public.is_valid_media_url(NEW.media_url, FALSE, 'chats', NEW.sender_id) THEN
      RAISE EXCEPTION 'Invalid or unauthorized message media_url.';
    END IF;
  END IF;

  IF NEW.reply_to IS NOT NULL THEN
    IF jsonb_typeof(NEW.reply_to) <> 'object' OR pg_column_size(NEW.reply_to) > 1536 THEN
      RAISE EXCEPTION 'Invalid message reply_to payload.';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_direct_message_write ON public.messages;
CREATE TRIGGER trg_validate_direct_message_write
  BEFORE INSERT OR UPDATE ON public.messages
  FOR EACH ROW EXECUTE FUNCTION public.validate_direct_message_write();

REVOKE ALL ON FUNCTION public.validate_direct_message_write() FROM PUBLIC, anon, authenticated;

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
    IF NOT public.is_valid_media_url(NEW.media_url, FALSE, 'chats', NEW.sender_id) THEN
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

CREATE OR REPLACE FUNCTION public.validate_report_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  IF NEW.reporter_id = NEW.reported_user_id THEN
    RAISE EXCEPTION 'Users cannot report themselves.';
  END IF;

  IF TG_OP = 'INSERT' OR NEW.reason IS DISTINCT FROM OLD.reason THEN
    NEW.reason := TRIM(COALESCE(NEW.reason, ''));
    IF char_length(NEW.reason) < 1 OR char_length(NEW.reason) > 200 THEN
      RAISE EXCEPTION 'Report reason must be between 1 and 200 characters.';
    END IF;
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.details IS DISTINCT FROM OLD.details)
     AND char_length(COALESCE(NEW.details, '')) > 1000 THEN
    RAISE EXCEPTION 'Report details cannot exceed 1000 characters.';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_report_write ON public.reports;
CREATE TRIGGER trg_validate_report_write
  BEFORE INSERT OR UPDATE ON public.reports
  FOR EACH ROW EXECUTE FUNCTION public.validate_report_write();

REVOKE ALL ON FUNCTION public.validate_report_write() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.protect_match_immutable_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.user1_id IS DISTINCT FROM OLD.user1_id
     OR NEW.user2_id IS DISTINCT FROM OLD.user2_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Immutable match fields cannot be changed.';
  END IF;

  IF current_setting('app.bypass_match_check', true) <> 'true'
     AND NOT private.is_admin_user() THEN
    IF NEW.user1_deleted_at IS DISTINCT FROM OLD.user1_deleted_at
       AND v_uid IS DISTINCT FROM OLD.user1_id THEN
      RAISE EXCEPTION 'Unauthorized: Only user1 can update user1_deleted_at.';
    END IF;
    IF NEW.user2_deleted_at IS DISTINCT FROM OLD.user2_deleted_at
       AND v_uid IS DISTINCT FROM OLD.user2_id THEN
      RAISE EXCEPTION 'Unauthorized: Only user2 can update user2_deleted_at.';
    END IF;
  END IF;

  IF NEW.last_message IS DISTINCT FROM OLD.last_message THEN
    IF current_setting('app.bypass_match_check', true) <> 'true'
       AND NOT private.is_admin_user() THEN
      IF (NEW.last_message->>'sender_id') IS DISTINCT FROM v_uid::text THEN
        -- Non-sender may only mark an existing peer last_message as read without altering content.
        IF OLD.last_message IS NULL
           OR NEW.last_message IS NULL
           OR (NEW.last_message - 'is_read') IS DISTINCT FROM (OLD.last_message - 'is_read')
           OR COALESCE((NEW.last_message->>'is_read')::boolean, FALSE) IS NOT TRUE THEN
          RAISE EXCEPTION 'Unauthorized: Cannot alter peer last_message content.';
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_match_immutable_fields ON public.matches;
CREATE TRIGGER trg_protect_match_immutable_fields
  BEFORE UPDATE ON public.matches
  FOR EACH ROW EXECUTE FUNCTION public.protect_match_immutable_fields();

REVOKE ALL ON FUNCTION public.protect_match_immutable_fields() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.protect_connection_request_immutable_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.sender_id IS DISTINCT FROM OLD.sender_id
     OR NEW.receiver_id IS DISTINCT FROM OLD.receiver_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Immutable connection request fields cannot be changed.';
  END IF;

  IF COALESCE(OLD.status, 'pending') IS DISTINCT FROM 'pending' THEN
    RAISE EXCEPTION 'Processed connection requests cannot be altered.';
  END IF;

  IF NEW.status = 'accepted' AND current_setting('app.allow_request_accept', true) <> 'true' THEN
    RAISE EXCEPTION 'Unauthorized: Use accept_connection_request RPC to accept requests.';
  END IF;

  IF OLD.sender_id IS DISTINCT FROM v_uid AND NEW.intro_message IS DISTINCT FROM OLD.intro_message THEN
    RAISE EXCEPTION 'Unauthorized: Only sender can edit intro_message.';
  END IF;

  IF COALESCE(NEW.status, 'pending') NOT IN ('pending', 'accepted', 'rejected') THEN
    RAISE EXCEPTION 'Invalid connection request status.';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_connection_request_immutable_fields ON public.connection_requests;
CREATE TRIGGER trg_protect_connection_request_immutable_fields
  BEFORE UPDATE ON public.connection_requests
  FOR EACH ROW EXECUTE FUNCTION public.protect_connection_request_immutable_fields();

REVOKE ALL ON FUNCTION public.protect_connection_request_immutable_fields() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.validate_connection_request_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  IF NEW.sender_id = NEW.receiver_id THEN
    RAISE EXCEPTION 'Cannot send connection request to yourself.';
  END IF;

  IF TG_OP = 'INSERT' OR NEW.intro_message IS DISTINCT FROM OLD.intro_message THEN
    NEW.intro_message := TRIM(COALESCE(NEW.intro_message, ''));
    IF NEW.intro_message = '' THEN
      RAISE EXCEPTION 'Intro message cannot be empty.';
    END IF;
    IF char_length(NEW.intro_message) > 500 THEN
      RAISE EXCEPTION 'Intro message cannot exceed 500 characters.';
    END IF;
  END IF;

  IF COALESCE(NEW.status, 'pending') NOT IN ('pending', 'accepted', 'rejected') THEN
    RAISE EXCEPTION 'Invalid connection request status.';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_connection_request_write ON public.connection_requests;
CREATE TRIGGER trg_validate_connection_request_write
  BEFORE INSERT OR UPDATE ON public.connection_requests
  FOR EACH ROW EXECUTE FUNCTION public.validate_connection_request_write();

REVOKE ALL ON FUNCTION public.validate_connection_request_write() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.protect_message_immutable_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_content_changed BOOLEAN;
BEGIN
  IF v_uid IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.match_id IS DISTINCT FROM OLD.match_id
     OR NEW.sender_id IS DISTINCT FROM OLD.sender_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Immutable message fields cannot be changed.';
  END IF;

  IF NEW.is_starred IS DISTINCT FROM OLD.is_starred THEN
    RAISE EXCEPTION 'Message starred status cannot be modified globally.';
  END IF;

  v_content_changed :=
       NEW.text IS DISTINCT FROM OLD.text
    OR NEW.type IS DISTINCT FROM OLD.type
    OR NEW.media_url IS DISTINCT FROM OLD.media_url
    OR NEW.duration_seconds IS DISTINCT FROM OLD.duration_seconds
    OR NEW.reply_to IS DISTINCT FROM OLD.reply_to
    OR NEW.is_deleted IS DISTINCT FROM OLD.is_deleted;

  IF v_content_changed THEN
    IF OLD.sender_id IS DISTINCT FROM v_uid THEN
      RAISE EXCEPTION 'Unauthorized: Only the sender can modify or delete message content.';
    END IF;
    IF COALESCE(OLD.is_deleted, FALSE) IS TRUE THEN
      RAISE EXCEPTION 'Deleted messages cannot be restored or edited.';
    END IF;
    IF NOT (
      COALESCE(NEW.is_deleted, FALSE) IS TRUE
      AND NEW.text = 'This message was deleted'
      AND NEW.media_url IS NULL
      AND NEW.type IS NOT DISTINCT FROM OLD.type
      AND NEW.duration_seconds IS NOT DISTINCT FROM OLD.duration_seconds
      AND NEW.reply_to IS NOT DISTINCT FROM OLD.reply_to
    ) THEN
      RAISE EXCEPTION 'Messages cannot be edited after sending; soft-delete instead.';
    END IF;
  END IF;

  IF NEW.reactions IS DISTINCT FROM OLD.reactions THEN
    IF current_setting('app.allow_reaction_update', true) <> 'true' THEN
      RAISE EXCEPTION 'Unauthorized: Use toggle_message_reaction RPC to update reactions.';
    END IF;
  END IF;

  IF NEW.is_read IS DISTINCT FROM OLD.is_read THEN
    IF current_setting('app.allow_read_update', true) <> 'true'
       AND (OLD.sender_id = v_uid OR COALESCE(NEW.is_read, FALSE) = FALSE) THEN
      RAISE EXCEPTION 'Unauthorized: Only recipient can mark messages read.';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_message_immutable_fields ON public.messages;
CREATE TRIGGER trg_protect_message_immutable_fields
  BEFORE UPDATE ON public.messages
  FOR EACH ROW EXECUTE FUNCTION public.protect_message_immutable_fields();

REVOKE ALL ON FUNCTION public.protect_message_immutable_fields() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.protect_room_message_immutable_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_content_changed BOOLEAN;
BEGIN
  IF v_uid IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.room_id IS DISTINCT FROM OLD.room_id
     OR NEW.sender_id IS DISTINCT FROM OLD.sender_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Immutable room message fields cannot be changed.';
  END IF;

  v_content_changed :=
       NEW.text IS DISTINCT FROM OLD.text
    OR NEW.type IS DISTINCT FROM OLD.type
    OR NEW.media_url IS DISTINCT FROM OLD.media_url
    OR NEW.duration_seconds IS DISTINCT FROM OLD.duration_seconds
    OR NEW.reply_to IS DISTINCT FROM OLD.reply_to
    OR NEW.is_deleted IS DISTINCT FROM OLD.is_deleted;

  IF v_content_changed THEN
    IF OLD.sender_id IS DISTINCT FROM v_uid THEN
      RAISE EXCEPTION 'Unauthorized: Only the sender can modify or delete room message content.';
    END IF;
    IF COALESCE(OLD.is_deleted, FALSE) IS TRUE THEN
      RAISE EXCEPTION 'Deleted room messages cannot be restored or edited.';
    END IF;
    IF NOT (
      COALESCE(NEW.is_deleted, FALSE) IS TRUE
      AND NEW.text = 'This message was deleted'
      AND NEW.media_url IS NULL
      AND NEW.type IS NOT DISTINCT FROM OLD.type
      AND NEW.duration_seconds IS NOT DISTINCT FROM OLD.duration_seconds
      AND NEW.reply_to IS NOT DISTINCT FROM OLD.reply_to
    ) THEN
      RAISE EXCEPTION 'Room messages cannot be edited after sending; soft-delete instead.';
    END IF;
  END IF;

  IF NEW.reactions IS DISTINCT FROM OLD.reactions THEN
    IF current_setting('app.allow_reaction_update', true) <> 'true' THEN
      RAISE EXCEPTION 'Unauthorized: Use toggle_message_reaction RPC to update reactions.';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_room_message_immutable_fields ON public.proximity_room_messages;
CREATE TRIGGER trg_protect_room_message_immutable_fields
  BEFORE UPDATE ON public.proximity_room_messages
  FOR EACH ROW EXECUTE FUNCTION public.protect_room_message_immutable_fields();

REVOKE ALL ON FUNCTION public.protect_room_message_immutable_fields() FROM PUBLIC, anon, authenticated;

-- ==============================================================================
-- Automatic User Profile Creation on Auth Signup
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, private
AS $$
BEGIN
  -- NOTE: no profile_picture is copied here. An OAuth provider photo
  -- (Google/Apple avatar_url/picture) must never become the user's
  -- profile picture — users choose one explicitly in profile setup.
  INSERT INTO public.users (id, email, name, is_profile_completed, is_email_verified)
  VALUES (
    new.id,
    LOWER(new.email),
    COALESCE(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', split_part(new.email, '@', 1)),
    FALSE,
    (new.email_confirmed_at IS NOT NULL)
  )
  ON CONFLICT (id) DO UPDATE SET
    email = LOWER(EXCLUDED.email),
    is_email_verified = (new.email_confirmed_at IS NOT NULL),
    updated_at = NOW();

  PERFORM private.restore_retained_blocks_for_user(new.id, new.email);
  RETURN new;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.sync_auth_user_to_profile()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, private
AS $$
BEGIN
  PERFORM set_config('app.bypass_sensitive_check', 'true', true);
  UPDATE public.users
  SET email = LOWER(COALESCE(NEW.email, email)),
      is_email_verified = (NEW.email_confirmed_at IS NOT NULL),
      updated_at = NOW()
  WHERE id = NEW.id;
  PERFORM set_config('app.bypass_sensitive_check', '', true);

  IF NEW.email IS NOT NULL THEN
    PERFORM private.restore_retained_blocks_for_user(NEW.id, NEW.email);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_updated ON auth.users;
CREATE TRIGGER on_auth_user_updated
  AFTER UPDATE OF email, email_confirmed_at ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.sync_auth_user_to_profile();

REVOKE ALL ON FUNCTION public.sync_auth_user_to_profile() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.on_public_user_inserted()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, private
AS $$
BEGIN
  IF NEW.email IS NOT NULL THEN
    PERFORM private.restore_retained_blocks_for_user(NEW.id, NEW.email);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_restore_retained_blocks ON public.users;
CREATE TRIGGER trg_restore_retained_blocks
  AFTER INSERT ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.on_public_user_inserted();

REVOKE ALL ON FUNCTION public.on_public_user_inserted() FROM PUBLIC, anon, authenticated;

-- ==============================================================================
-- Row Level Security (RLS) Policies (Hardened & Active-User Enforced)
-- ==============================================================================
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.blocks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.likes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.connection_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.matches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.proximity_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.proximity_room_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;

-- 1. Users Table Policies
DROP POLICY IF EXISTS "Public profiles are viewable by authenticated users" ON public.users;
DROP POLICY IF EXISTS "Users viewable by authenticated users" ON public.users;
DROP POLICY IF EXISTS "Users can view own profile or admins view all" ON public.users;
CREATE POLICY "Users can view own profile or admins view all" ON public.users
  FOR SELECT TO authenticated
  USING (id = (select auth.uid()) OR private.is_admin_user() = true);

DROP POLICY IF EXISTS "Users can insert their own profile" ON public.users;
CREATE POLICY "Users can insert their own profile" ON public.users
  FOR INSERT TO authenticated
  WITH CHECK (id = (select auth.uid()));

DROP POLICY IF EXISTS "Users can update their own profile" ON public.users;
DROP POLICY IF EXISTS "Users can update own profile" ON public.users;
CREATE POLICY "Users can update own profile" ON public.users
  FOR UPDATE TO authenticated
  USING ((id = (select auth.uid()) AND private.is_active_user()) OR private.is_admin_user() = true)
  WITH CHECK ((id = (select auth.uid()) AND private.is_active_user()) OR private.is_admin_user() = true);

DROP POLICY IF EXISTS "Admins or owners can delete profile" ON public.users;
DROP POLICY IF EXISTS "Admins only can delete profile" ON public.users;
CREATE POLICY "Admins only can delete profile" ON public.users
  FOR DELETE TO authenticated
  USING (private.is_admin_user() = true);

-- 2. Blocks Policies (Only blocker may read their own block list)
DROP POLICY IF EXISTS "Users can view and manage blocks" ON public.blocks;
DROP POLICY IF EXISTS "Users can view blocks they are part of" ON public.blocks;
DROP POLICY IF EXISTS "Users can view own created blocks" ON public.blocks;
CREATE POLICY "Users can view own created blocks" ON public.blocks
  FOR SELECT TO authenticated
  USING (blocker_id = (select auth.uid()) AND private.is_active_user());

DROP POLICY IF EXISTS "Users can create blocks" ON public.blocks;
CREATE POLICY "Users can create blocks" ON public.blocks
  FOR INSERT TO authenticated
  WITH CHECK (
    blocker_id = (select auth.uid())
    AND blocked_id <> (select auth.uid())
    AND private.is_active_user()
  );

DROP POLICY IF EXISTS "Users can remove their blocks" ON public.blocks;
CREATE POLICY "Users can remove their blocks" ON public.blocks
  FOR DELETE TO authenticated
  USING (blocker_id = (select auth.uid()) AND private.is_active_user());

-- 3. Likes Policies
DROP POLICY IF EXISTS "Users can manage their likes" ON public.likes;
DROP POLICY IF EXISTS "Users can view likes they sent or received" ON public.likes;
CREATE POLICY "Users can view likes they sent or received" ON public.likes
  FOR SELECT TO authenticated
  USING (
    (sender_id = (select auth.uid()) OR receiver_id = (select auth.uid()))
    AND private.is_active_user()
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = sender_id AND b.blocked_id = receiver_id)
         OR (b.blocker_id = receiver_id AND b.blocked_id = sender_id)
    )
  );

DROP POLICY IF EXISTS "Users can insert likes" ON public.likes;
CREATE POLICY "Users can insert likes" ON public.likes
  FOR INSERT TO authenticated
  WITH CHECK (
    sender_id = (select auth.uid())
    AND receiver_id <> (select auth.uid())
    AND private.is_active_user()
    AND NOT EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = receiver_id
        AND (COALESCE(u.is_deleted, FALSE) = TRUE OR COALESCE(u.is_banned, FALSE) = TRUE)
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = (select auth.uid()) AND b.blocked_id = receiver_id)
         OR (b.blocker_id = receiver_id AND b.blocked_id = (select auth.uid()))
    )
  );

DROP POLICY IF EXISTS "Users can delete likes" ON public.likes;
CREATE POLICY "Users can delete likes" ON public.likes
  FOR DELETE TO authenticated
  USING (
    sender_id = (select auth.uid())
    AND private.is_active_user()
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = sender_id AND b.blocked_id = receiver_id)
         OR (b.blocker_id = receiver_id AND b.blocked_id = sender_id)
    )
  );

-- 4. Connection Requests Policies
DROP POLICY IF EXISTS "Users can manage connection requests" ON public.connection_requests;
DROP POLICY IF EXISTS "Users can view requests they sent or received" ON public.connection_requests;
CREATE POLICY "Users can view requests they sent or received" ON public.connection_requests
  FOR SELECT TO authenticated
  USING (
    (sender_id = (select auth.uid()) OR receiver_id = (select auth.uid()))
    AND private.is_active_user()
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = sender_id AND b.blocked_id = receiver_id)
         OR (b.blocker_id = receiver_id AND b.blocked_id = sender_id)
    )
  );

DROP POLICY IF EXISTS "Users can insert connection requests" ON public.connection_requests;
CREATE POLICY "Users can insert connection requests" ON public.connection_requests
  FOR INSERT TO authenticated
  WITH CHECK (
    sender_id = (select auth.uid())
    AND receiver_id <> (select auth.uid())
    AND COALESCE(status, 'pending') = 'pending'
    AND private.is_active_user()
    AND NOT EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = receiver_id
        AND (COALESCE(u.is_deleted, FALSE) = TRUE OR COALESCE(u.is_banned, FALSE) = TRUE)
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.matches m
      WHERE (m.user1_id = (select auth.uid()) AND m.user2_id = receiver_id)
         OR (m.user1_id = receiver_id AND m.user2_id = (select auth.uid()))
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = (select auth.uid()) AND b.blocked_id = receiver_id)
         OR (b.blocker_id = receiver_id AND b.blocked_id = (select auth.uid()))
    )
  );

DROP POLICY IF EXISTS "Users can update connection requests" ON public.connection_requests;
CREATE POLICY "Users can update connection requests" ON public.connection_requests
  FOR UPDATE TO authenticated
  USING (
    (sender_id = (select auth.uid()) OR receiver_id = (select auth.uid()))
    AND COALESCE(status, 'pending') = 'pending'
    AND private.is_active_user()
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = sender_id AND b.blocked_id = receiver_id)
         OR (b.blocker_id = receiver_id AND b.blocked_id = sender_id)
    )
  )
  WITH CHECK (
    private.is_active_user()
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = sender_id AND b.blocked_id = receiver_id)
         OR (b.blocker_id = receiver_id AND b.blocked_id = sender_id)
    )
    AND (
      (receiver_id = (select auth.uid()) AND status IN ('pending', 'rejected'))
      OR (sender_id = (select auth.uid()) AND status = 'pending')
    )
  );

DROP POLICY IF EXISTS "Users can delete connection requests" ON public.connection_requests;
CREATE POLICY "Users can delete connection requests" ON public.connection_requests
  FOR DELETE TO authenticated
  USING (
    (sender_id = (select auth.uid()) OR receiver_id = (select auth.uid()))
    AND private.is_active_user()
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = sender_id AND b.blocked_id = receiver_id)
         OR (b.blocker_id = receiver_id AND b.blocked_id = sender_id)
    )
  );

-- 5. Matches Policies (Created solely by SECURITY DEFINER RPCs)
DROP POLICY IF EXISTS "Participants can manage matches" ON public.matches;
DROP POLICY IF EXISTS "Participants can view matches" ON public.matches;
DROP POLICY IF EXISTS "Participants can view their matches" ON public.matches;
CREATE POLICY "Participants can view their matches" ON public.matches
  FOR SELECT TO authenticated
  USING (
    private.is_admin_user() = true
    OR (
      (user1_id = (select auth.uid()) OR user2_id = (select auth.uid()))
      AND private.is_active_user()
      AND NOT EXISTS (
        SELECT 1 FROM public.blocks b
        WHERE (b.blocker_id = user1_id AND b.blocked_id = user2_id)
           OR (b.blocker_id = user2_id AND b.blocked_id = user1_id)
      )
    )
  );

DROP POLICY IF EXISTS "Participants can create matches" ON public.matches;
DROP POLICY IF EXISTS "Matches created only by server RPCs" ON public.matches;
CREATE POLICY "Matches created only by server RPCs" ON public.matches
  FOR INSERT TO authenticated
  WITH CHECK (false);

DROP POLICY IF EXISTS "Participants can update matches" ON public.matches;
CREATE POLICY "Participants can update matches" ON public.matches
  FOR UPDATE TO authenticated
  USING (
    (user1_id = (select auth.uid()) OR user2_id = (select auth.uid()))
    AND private.is_active_user()
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = user1_id AND b.blocked_id = user2_id)
         OR (b.blocker_id = user2_id AND b.blocked_id = user1_id)
    )
  )
  WITH CHECK (
    (user1_id = (select auth.uid()) OR user2_id = (select auth.uid()))
    AND private.is_active_user()
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = user1_id AND b.blocked_id = user2_id)
         OR (b.blocker_id = user2_id AND b.blocked_id = user1_id)
    )
  );

DROP POLICY IF EXISTS "Participants can delete matches" ON public.matches;
CREATE POLICY "Participants can delete matches" ON public.matches
  FOR DELETE TO authenticated
  USING (
    (user1_id = (select auth.uid()) OR user2_id = (select auth.uid()))
    AND private.is_active_user()
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = user1_id AND b.blocked_id = user2_id)
         OR (b.blocker_id = user2_id AND b.blocked_id = user1_id)
    )
  );

-- 6. Messages Policies
DROP POLICY IF EXISTS "Participants can view messages" ON public.messages;
DROP POLICY IF EXISTS "Match participants can view messages" ON public.messages;
CREATE POLICY "Match participants can view messages" ON public.messages
  FOR SELECT TO authenticated
  USING (
    private.is_active_user()
    AND EXISTS (
      SELECT 1 FROM public.matches m
      WHERE m.id = match_id
        AND (
          (m.user1_id = (select auth.uid()) AND (m.user1_deleted_at IS NULL OR messages.created_at > m.user1_deleted_at))
          OR
          (m.user2_id = (select auth.uid()) AND (m.user2_deleted_at IS NULL OR messages.created_at > m.user2_deleted_at))
        )
        AND NOT EXISTS (
          SELECT 1 FROM public.blocks b
          WHERE (b.blocker_id = m.user1_id AND b.blocked_id = m.user2_id)
             OR (b.blocker_id = m.user2_id AND b.blocked_id = m.user1_id)
        )
    )
  );

DROP POLICY IF EXISTS "Participants can insert messages" ON public.messages;
DROP POLICY IF EXISTS "Match participants can insert messages" ON public.messages;
CREATE POLICY "Match participants can insert messages" ON public.messages
  FOR INSERT TO authenticated
  WITH CHECK (
    sender_id = (select auth.uid())
    AND private.is_active_user()
    AND EXISTS (
      SELECT 1 FROM public.matches m
      WHERE m.id = match_id
        AND (m.user1_id = (select auth.uid()) OR m.user2_id = (select auth.uid()))
        AND NOT EXISTS (
          SELECT 1 FROM public.blocks b
          WHERE (b.blocker_id = m.user1_id AND b.blocked_id = m.user2_id)
             OR (b.blocker_id = m.user2_id AND b.blocked_id = m.user1_id)
        )
    )
  );

DROP POLICY IF EXISTS "Participants can update messages" ON public.messages;
DROP POLICY IF EXISTS "Match participants can update messages" ON public.messages;
CREATE POLICY "Match participants can update messages" ON public.messages
  FOR UPDATE TO authenticated
  USING (
    private.is_active_user()
    AND EXISTS (
      SELECT 1 FROM public.matches m
      WHERE m.id = match_id
        AND (m.user1_id = (select auth.uid()) OR m.user2_id = (select auth.uid()))
        AND NOT EXISTS (
          SELECT 1 FROM public.blocks b
          WHERE (b.blocker_id = m.user1_id AND b.blocked_id = m.user2_id)
             OR (b.blocker_id = m.user2_id AND b.blocked_id = m.user1_id)
        )
    )
  )
  WITH CHECK (
    private.is_active_user()
    AND EXISTS (
      SELECT 1 FROM public.matches m
      WHERE m.id = match_id
        AND (m.user1_id = (select auth.uid()) OR m.user2_id = (select auth.uid()))
        AND NOT EXISTS (
          SELECT 1 FROM public.blocks b
          WHERE (b.blocker_id = m.user1_id AND b.blocked_id = m.user2_id)
             OR (b.blocker_id = m.user2_id AND b.blocked_id = m.user1_id)
        )
    )
  );

DROP POLICY IF EXISTS "Senders can delete messages" ON public.messages;
CREATE POLICY "Senders can delete messages" ON public.messages
  FOR DELETE TO authenticated
  USING (
    sender_id = (select auth.uid())
    AND private.is_active_user()
    AND EXISTS (
      SELECT 1 FROM public.matches m
      WHERE m.id = match_id
        AND (m.user1_id = (select auth.uid()) OR m.user2_id = (select auth.uid()))
        AND NOT EXISTS (
          SELECT 1 FROM public.blocks b
          WHERE (b.blocker_id = m.user1_id AND b.blocked_id = m.user2_id)
             OR (b.blocker_id = m.user2_id AND b.blocked_id = m.user1_id)
        )
    )
  );

-- 7. Proximity Public Rooms Policies
DROP POLICY IF EXISTS "Creators manage proximity rooms" ON public.proximity_rooms;
DROP POLICY IF EXISTS "Public proximity rooms read" ON public.proximity_rooms;
DROP POLICY IF EXISTS "Anyone authenticated can view proximity rooms" ON public.proximity_rooms;
CREATE POLICY "Anyone authenticated can view proximity rooms" ON public.proximity_rooms
  FOR SELECT TO authenticated
  USING (
    private.is_admin_user() = true
    OR (private.is_active_user() AND private.is_user_in_room_range(id, (select auth.uid())))
  );

DROP POLICY IF EXISTS "Users can create proximity rooms" ON public.proximity_rooms;
CREATE POLICY "Users can create proximity rooms" ON public.proximity_rooms
  FOR INSERT TO authenticated
  WITH CHECK (
    creator_id = (select auth.uid())
    AND private.is_active_user()
    AND (COALESCE(is_global, FALSE) = FALSE OR private.is_admin_user() = true)
  );

DROP POLICY IF EXISTS "Creators or Admins can update proximity rooms" ON public.proximity_rooms;
CREATE POLICY "Creators or Admins can update proximity rooms" ON public.proximity_rooms
  FOR UPDATE TO authenticated
  USING ((creator_id = (select auth.uid()) AND private.is_active_user()) OR private.is_admin_user() = true)
  WITH CHECK ((creator_id = (select auth.uid()) AND private.is_active_user() AND (COALESCE(is_global, FALSE) = FALSE OR private.is_admin_user() = true)) OR private.is_admin_user() = true);

DROP POLICY IF EXISTS "Creators or Admins can delete proximity rooms" ON public.proximity_rooms;
CREATE POLICY "Creators or Admins can delete proximity rooms" ON public.proximity_rooms
  FOR DELETE TO authenticated
  USING ((creator_id = (select auth.uid()) AND private.is_active_user()) OR private.is_admin_user() = true);

-- 8. Proximity Room Messages Policies
DROP POLICY IF EXISTS "Proximity room messages read" ON public.proximity_room_messages;
DROP POLICY IF EXISTS "Anyone authenticated can view room messages" ON public.proximity_room_messages;
CREATE POLICY "Anyone authenticated can view room messages" ON public.proximity_room_messages
  FOR SELECT TO authenticated
  USING (
    private.is_admin_user() = true
    OR (
      private.is_active_user()
      AND private.is_user_in_room_range(room_id, (select auth.uid()))
      AND NOT EXISTS (
        SELECT 1 FROM public.blocks b
        WHERE (b.blocker_id = (select auth.uid()) AND b.blocked_id = sender_id)
           OR (b.blocker_id = sender_id AND b.blocked_id = (select auth.uid()))
      )
    )
  );

DROP POLICY IF EXISTS "Proximity room messages insert" ON public.proximity_room_messages;
DROP POLICY IF EXISTS "Users can insert room messages" ON public.proximity_room_messages;
CREATE POLICY "Users can insert room messages" ON public.proximity_room_messages
  FOR INSERT TO authenticated
  WITH CHECK (
    sender_id = (select auth.uid())
    AND private.is_active_user()
    AND private.is_user_in_room_range(room_id, (select auth.uid()))
  );

DROP POLICY IF EXISTS "Anyone authenticated can update room messages" ON public.proximity_room_messages;
DROP POLICY IF EXISTS "Users can update own room messages" ON public.proximity_room_messages;
DROP POLICY IF EXISTS "Authenticated users can update room messages" ON public.proximity_room_messages;
CREATE POLICY "Authenticated users can update room messages" ON public.proximity_room_messages
  FOR UPDATE TO authenticated
  USING (
    sender_id = (select auth.uid())
    AND private.is_active_user()
    AND private.is_user_in_room_range(room_id, (select auth.uid()))
  )
  WITH CHECK (
    sender_id = (select auth.uid())
    AND private.is_active_user()
    AND private.is_user_in_room_range(room_id, (select auth.uid()))
  );

DROP POLICY IF EXISTS "Users can delete own room messages" ON public.proximity_room_messages;
CREATE POLICY "Users can delete own room messages" ON public.proximity_room_messages
  FOR DELETE TO authenticated
  USING (
    sender_id = (select auth.uid())
    AND private.is_active_user()
    AND private.is_user_in_room_range(room_id, (select auth.uid()))
  );

-- 9. Reports & Admin Audit Logs Policies
DROP POLICY IF EXISTS "Admins can view and update reports" ON public.reports;
DROP POLICY IF EXISTS "Admins can view reports" ON public.reports;
CREATE POLICY "Admins can view reports" ON public.reports
  FOR SELECT TO authenticated
  USING (private.is_admin_user() = true);

DROP POLICY IF EXISTS "Users can insert reports" ON public.reports;
DROP POLICY IF EXISTS "Users can file reports" ON public.reports;
CREATE POLICY "Users can file reports" ON public.reports
  FOR INSERT TO authenticated
  WITH CHECK (
    reporter_id = (select auth.uid())
    AND reported_user_id <> (select auth.uid())
    AND private.is_active_user()
  );

DROP POLICY IF EXISTS "Admins can update reports" ON public.reports;
CREATE POLICY "Admins can update reports" ON public.reports
  FOR UPDATE TO authenticated
  USING (private.is_admin_user() = true)
  WITH CHECK (private.is_admin_user() = true);

DROP POLICY IF EXISTS "Admins can delete reports" ON public.reports;
CREATE POLICY "Admins can delete reports" ON public.reports
  FOR DELETE TO authenticated
  USING (private.is_admin_user() = true);

DROP POLICY IF EXISTS "Admins can view audit logs" ON public.admin_audit_logs;
CREATE POLICY "Admins can view audit logs" ON public.admin_audit_logs
  FOR SELECT TO authenticated
  USING (private.is_admin_user() = true);

DROP POLICY IF EXISTS "No direct audit log writes" ON public.admin_audit_logs;
CREATE POLICY "No direct audit log writes" ON public.admin_audit_logs
  FOR INSERT TO authenticated
  WITH CHECK (false);

-- ==============================================================================
-- Supabase Realtime Channels Publication
-- ==============================================================================
ALTER TABLE public.users REPLICA IDENTITY DEFAULT;
ALTER TABLE public.blocks REPLICA IDENTITY FULL;
ALTER TABLE public.likes REPLICA IDENTITY FULL;
ALTER TABLE public.connection_requests REPLICA IDENTITY FULL;
ALTER TABLE public.matches REPLICA IDENTITY FULL;
-- Chat messages soft-delete via UPDATE (is_deleted = TRUE), so DEFAULT avoids
-- duplicating large text/reply_to/reactions payloads in WAL & Realtime on
-- every read-receipt or reaction UPDATE.
ALTER TABLE public.messages REPLICA IDENTITY DEFAULT;
ALTER TABLE public.proximity_rooms REPLICA IDENTITY DEFAULT;
ALTER TABLE public.proximity_room_messages REPLICA IDENTITY DEFAULT;
ALTER TABLE public.reports REPLICA IDENTITY DEFAULT;

DO $$
DECLARE
  t TEXT;
  tables TEXT[] := ARRAY[
    'blocks',
    'likes',
    'connection_requests',
    'matches',
    'messages',
    'proximity_rooms',
    'proximity_room_messages',
    'reports'
  ];
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'users'
  ) THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.users;
  END IF;

  FOREACH t IN ARRAY tables LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = t
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
    END IF;
  END LOOP;
END $$;

-- ==============================================================================
-- Supabase Storage Setup (Legacy `avatars` Bucket Cleanup & Hardened Policies)
-- ==============================================================================
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'avatars',
  'avatars',
  true,
  5242880,
  ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/gif']
)
ON CONFLICT (id) DO UPDATE SET
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "Public avatar access" ON storage.objects;
DROP POLICY IF EXISTS "Users can list own avatars" ON storage.objects;
CREATE POLICY "Users can list own avatars" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (
      owner = (select auth.uid())
      OR name LIKE ('profiles/' || (select auth.uid())::text || '/%')
      OR name LIKE ('chats/' || (select auth.uid())::text || '/%')
      OR name LIKE ((select auth.uid())::text || '/%')
    )
  );

DROP POLICY IF EXISTS "Authenticated user avatar upload" ON storage.objects;
CREATE POLICY "Authenticated user avatar upload" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'avatars'
    AND private.is_active_user()
    AND (
      owner = (select auth.uid())
      OR name LIKE ('profiles/' || (select auth.uid())::text || '/%')
      OR name LIKE ((select auth.uid())::text || '/%')
    )
  );

DROP POLICY IF EXISTS "Users can update own avatar" ON storage.objects;
CREATE POLICY "Users can update own avatar" ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'avatars'
    AND private.is_active_user()
    AND (
      owner = (select auth.uid())
      OR name LIKE ('profiles/' || (select auth.uid())::text || '/%')
      OR name LIKE ((select auth.uid())::text || '/%')
    )
  );

DROP POLICY IF EXISTS "Users can delete own avatar" ON storage.objects;
CREATE POLICY "Users can delete own avatar" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (
      owner = (select auth.uid())
      OR name LIKE ('profiles/' || (select auth.uid())::text || '/%')
      OR name LIKE ('chats/' || (select auth.uid())::text || '/%')
      OR name LIKE ((select auth.uid())::text || '/%')
    )
  );

-- ==============================================================================
-- Automated Profile & Data Cleanup Triggers on User Deletion
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.cleanup_deleted_user_data()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, storage, extensions, private
AS $$
DECLARE
  target_user_id UUID;
BEGIN
  target_user_id := OLD.id;

  PERFORM private.archive_safety_records_for_user(target_user_id);

  DELETE FROM public.reports
  WHERE reporter_id = target_user_id OR reported_user_id = target_user_id;

  DELETE FROM public.proximity_room_messages
  WHERE sender_id = target_user_id;

  DELETE FROM public.proximity_rooms
  WHERE creator_id = target_user_id;

  DELETE FROM public.messages
  WHERE sender_id = target_user_id;

  DELETE FROM public.matches
  WHERE user1_id = target_user_id OR user2_id = target_user_id;

  DELETE FROM public.connection_requests
  WHERE sender_id = target_user_id OR receiver_id = target_user_id;

  DELETE FROM public.likes
  WHERE sender_id = target_user_id OR receiver_id = target_user_id;

  DELETE FROM public.blocks
  WHERE blocker_id = target_user_id OR blocked_id = target_user_id;

  DELETE FROM public.security_rate_limits
  WHERE rate_key LIKE ('%:' || target_user_id::text);

  IF TG_TABLE_SCHEMA = 'auth' AND TG_TABLE_NAME = 'users' THEN
    DELETE FROM public.users WHERE id = target_user_id;
  END IF;

  RETURN OLD;
END;
$$;

REVOKE ALL ON FUNCTION public.cleanup_deleted_user_data() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_cleanup_user_data ON public.users;
CREATE TRIGGER trg_cleanup_user_data
  BEFORE DELETE ON public.users
  FOR EACH ROW
  EXECUTE FUNCTION public.cleanup_deleted_user_data();

DROP TRIGGER IF EXISTS trg_cleanup_auth_user_data ON auth.users;
CREATE TRIGGER trg_cleanup_auth_user_data
  BEFORE DELETE ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.cleanup_deleted_user_data();

-- ==============================================================================
-- Batched Profile Lookup, Atomic Social/Chat RPCs & Ephemeral Data Cleanup
-- ==============================================================================
DROP FUNCTION IF EXISTS public.get_profiles_summary(UUID[]);
CREATE OR REPLACE FUNCTION public.get_profiles_summary(p_user_ids UUID[])
RETURNS TABLE (
  id UUID,
  name TEXT,
  age INT,
  bio TEXT,
  gender TEXT,
  interests TEXT[],
  photos TEXT[],
  profile_picture TEXT,
  likes_count INT,
  is_ghost_mode BOOLEAN,
  is_deleted BOOLEAN,
  is_banned BOOLEAN,
  is_profile_completed BOOLEAN,
  last_active TIMESTAMPTZ,
  about_me TEXT,
  prompt_question TEXT,
  prompt_answer TEXT,
  favorite_song TEXT,
  favorite_movie TEXT,
  favorite_food TEXT,
  currently TEXT,
  looking_for TEXT,
  occupation TEXT
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, auth, private
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_is_admin BOOLEAN;
  v_ids UUID[] := p_user_ids[1:100];
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated.';
  END IF;

  v_is_admin := private.is_admin_user();

  IF NOT v_is_admin AND NOT private.is_active_user() THEN
    RETURN;
  END IF;

  IF NOT v_is_admin AND NOT private.consume_discovery_rate_limit(v_uid, 'profile_summary', 90, 300) THEN
    RAISE EXCEPTION 'Rate limit exceeded. Please slow down.';
  END IF;

  RETURN QUERY
  SELECT
    u.id::UUID,
    u.name::TEXT,
    u.age::INT,
    u.bio::TEXT,
    u.gender::TEXT,
    u.interests::TEXT[],
    u.photos::TEXT[],
    u.profile_picture::TEXT,
    COALESCE(u.likes_count, 0)::INT AS likes_count,
    CASE
      WHEN u.id = v_uid OR v_is_admin OR EXISTS (
        SELECT 1 FROM public.matches m
        WHERE (m.user1_id = v_uid AND m.user2_id = u.id)
           OR (m.user1_id = u.id AND m.user2_id = v_uid)
      ) THEN COALESCE(u.is_ghost_mode, FALSE)
      ELSE FALSE
    END::BOOLEAN AS is_ghost_mode,
    COALESCE(u.is_deleted, FALSE)::BOOLEAN AS is_deleted,
    CASE
      WHEN u.id = v_uid OR v_is_admin OR EXISTS (
        SELECT 1 FROM public.matches m
        WHERE (m.user1_id = v_uid AND m.user2_id = u.id)
           OR (m.user1_id = u.id AND m.user2_id = v_uid)
      ) THEN COALESCE(u.is_banned, FALSE)
      ELSE FALSE
    END::BOOLEAN AS is_banned,
    COALESCE(u.is_profile_completed, FALSE)::BOOLEAN AS is_profile_completed,
    CASE
      WHEN COALESCE(u.is_ghost_mode, FALSE) = TRUE AND u.id <> v_uid AND NOT v_is_admin
        THEN TIMESTAMPTZ '1970-01-01T00:00:00Z'
      ELSE u.last_active
    END::TIMESTAMPTZ AS last_active,
    COALESCE(u.about_me, '')::TEXT AS about_me,
    COALESCE(u.prompt_question, '')::TEXT AS prompt_question,
    COALESCE(u.prompt_answer, '')::TEXT AS prompt_answer,
    COALESCE(u.favorite_song, '')::TEXT AS favorite_song,
    COALESCE(u.favorite_movie, '')::TEXT AS favorite_movie,
    COALESCE(u.favorite_food, '')::TEXT AS favorite_food,
    COALESCE(u.currently, '')::TEXT AS currently,
    COALESCE(u.looking_for, '')::TEXT AS looking_for,
    COALESCE(u.occupation, '')::TEXT AS occupation
  FROM public.users u
  WHERE v_ids IS NOT NULL
    AND u.id = ANY(v_ids)
    AND (
      u.id = v_uid
      OR v_is_admin
      OR (
        NOT EXISTS (
          SELECT 1 FROM public.blocks b
          WHERE (b.blocker_id = v_uid AND b.blocked_id = u.id)
             OR (b.blocker_id = u.id AND b.blocked_id = v_uid)
        )
        AND (
          EXISTS (
            SELECT 1 FROM public.matches m
            WHERE (m.user1_id = v_uid AND m.user2_id = u.id)
               OR (m.user1_id = u.id AND m.user2_id = v_uid)
          )
          OR EXISTS (
            SELECT 1 FROM public.connection_requests cr
            WHERE ((cr.sender_id = v_uid AND cr.receiver_id = u.id)
                OR (cr.sender_id = u.id AND cr.receiver_id = v_uid))
              AND cr.status = 'pending'
          )
          OR EXISTS (
            SELECT 1 FROM public.likes l
            WHERE (l.sender_id = v_uid AND l.receiver_id = u.id)
               OR (l.sender_id = u.id AND l.receiver_id = v_uid)
          )
          OR EXISTS (
            SELECT 1 FROM public.proximity_rooms pr
            WHERE pr.creator_id = u.id
              AND COALESCE(u.is_deleted, FALSE) = FALSE
              AND COALESCE(u.is_banned, FALSE) = FALSE
              AND COALESCE(u.is_ghost_mode, FALSE) = FALSE
              AND private.is_user_in_room_range(pr.id, v_uid)
          )
          OR EXISTS (
            SELECT 1 FROM public.proximity_room_messages prm
            WHERE prm.sender_id = u.id
              AND private.is_user_in_room_range(prm.room_id, v_uid)
          )
          OR (
            COALESCE(u.is_profile_completed, FALSE) = TRUE
            AND TRIM(COALESCE(u.profile_picture, '')) <> ''
            AND COALESCE(cardinality(u.photos), 0) >= 2
            AND u.photos[1] = u.profile_picture
            AND COALESCE(u.is_ghost_mode, FALSE) = FALSE
            AND COALESCE(u.is_deleted, FALSE) = FALSE
            AND COALESCE(u.is_banned, FALSE) = FALSE
          )
        )
      )
    )
  LIMIT 100;
END;
$$;

REVOKE ALL ON FUNCTION public.get_profiles_summary(UUID[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_profiles_summary(UUID[]) TO authenticated;

DROP FUNCTION IF EXISTS public.send_like_and_check_match(UUID);
CREATE OR REPLACE FUNCTION public.send_like_and_check_match(p_target_user_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_u1 UUID;
  v_u2 UUID;
  v_is_mutual BOOLEAN := FALSE;
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() THEN
    RAISE EXCEPTION 'Account is restricted or inactive.';
  END IF;
  IF p_target_user_id IS NULL OR p_target_user_id = v_uid THEN
    RETURN FALSE;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.id = p_target_user_id
      AND (COALESCE(u.is_deleted, FALSE) = TRUE OR COALESCE(u.is_banned, FALSE) = TRUE)
  ) THEN
    RETURN FALSE;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = v_uid AND b.blocked_id = p_target_user_id)
       OR (b.blocker_id = p_target_user_id AND b.blocked_id = v_uid)
  ) THEN
    RETURN FALSE;
  END IF;

  v_u1 := LEAST(v_uid, p_target_user_id);
  v_u2 := GREATEST(v_uid, p_target_user_id);
  PERFORM pg_advisory_xact_lock(hashtext(v_u1::text), hashtext(v_u2::text));

  IF NOT EXISTS (
    SELECT 1 FROM public.likes l
    WHERE l.sender_id = v_uid
      AND l.receiver_id = p_target_user_id
  ) THEN
    INSERT INTO public.likes (sender_id, receiver_id, created_at)
    VALUES (v_uid, p_target_user_id, NOW())
    ON CONFLICT DO NOTHING;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.likes l
    WHERE l.sender_id = p_target_user_id
      AND l.receiver_id = v_uid
  ) INTO v_is_mutual;

  IF v_is_mutual THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.matches m
      WHERE (m.user1_id = v_u1 AND m.user2_id = v_u2)
         OR (m.user1_id = v_u2 AND m.user2_id = v_u1)
    ) THEN
      INSERT INTO public.matches (user1_id, user2_id, created_at)
      VALUES (v_u1, v_u2, NOW())
      ON CONFLICT DO NOTHING;
    END IF;
  END IF;

  RETURN v_is_mutual;
END;
$$;

REVOKE ALL ON FUNCTION public.send_like_and_check_match(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_like_and_check_match(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.send_connection_request_safe(
  p_target_user_id UUID,
  p_intro_message TEXT
)
RETURNS TABLE (
  action TEXT,
  match_id UUID
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_intro TEXT;
  v_reverse_id UUID;
  v_match_id UUID;
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() THEN
    RAISE EXCEPTION 'Account is restricted or inactive.';
  END IF;
  IF p_target_user_id IS NULL OR p_target_user_id = v_uid THEN
    RAISE EXCEPTION 'Cannot send a connection request to yourself.';
  END IF;

  v_intro := LEFT(TRIM(COALESCE(p_intro_message, '')), 500);
  IF v_intro = '' THEN
    RAISE EXCEPTION 'Intro message cannot be empty.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.id = p_target_user_id
      AND (COALESCE(u.is_deleted, FALSE) = TRUE OR COALESCE(u.is_banned, FALSE) = TRUE)
  ) THEN
    RAISE EXCEPTION 'Cannot send connection request to this user.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = v_uid AND b.blocked_id = p_target_user_id)
       OR (b.blocker_id = p_target_user_id AND b.blocked_id = v_uid)
  ) THEN
    RAISE EXCEPTION 'Cannot send connection request to this user.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.matches m
    WHERE (m.user1_id = v_uid AND m.user2_id = p_target_user_id)
       OR (m.user1_id = p_target_user_id AND m.user2_id = v_uid)
  ) THEN
    RAISE EXCEPTION 'You are already connected with this user.';
  END IF;

  SELECT cr.id INTO v_reverse_id
  FROM public.connection_requests cr
  WHERE cr.sender_id = p_target_user_id
    AND cr.receiver_id = v_uid
    AND cr.status = 'pending'
  LIMIT 1;

  IF v_reverse_id IS NOT NULL THEN
    v_match_id := public.accept_connection_request(v_reverse_id);
    RETURN QUERY SELECT 'matched'::TEXT, v_match_id;
    RETURN;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.connection_requests cr
    WHERE cr.sender_id = v_uid
      AND cr.receiver_id = p_target_user_id
      AND cr.status = 'rejected'
  ) THEN
    RAISE EXCEPTION 'This connection request was already declined.';
  END IF;

  INSERT INTO public.connection_requests (sender_id, receiver_id, intro_message, status, created_at)
  VALUES (v_uid, p_target_user_id, v_intro, 'pending', NOW())
  ON CONFLICT (sender_id, receiver_id) DO UPDATE SET
    intro_message = EXCLUDED.intro_message,
    status = 'pending',
    created_at = NOW()
  WHERE public.connection_requests.status = 'pending';

  RETURN QUERY SELECT 'requested'::TEXT, NULL::UUID;
END;
$$;

REVOKE ALL ON FUNCTION public.send_connection_request_safe(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_connection_request_safe(UUID, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.send_direct_message(
  p_match_id UUID,
  p_text TEXT,
  p_type TEXT DEFAULT 'text',
  p_media_url TEXT DEFAULT NULL,
  p_duration_seconds INT DEFAULT NULL,
  p_reply_to JSONB DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, auth, private
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_peer_id UUID;
  v_msg_id UUID;
  v_u1_del TIMESTAMPTZ;
  v_u2_del TIMESTAMPTZ;
  v_now TIMESTAMPTZ;
  v_text TEXT := LEFT(COALESCE(p_text, ''), 2000);
  v_type TEXT := COALESCE(NULLIF(TRIM(p_type), ''), 'text');
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() THEN
    RAISE EXCEPTION 'Account is restricted or inactive.';
  END IF;

  IF v_type NOT IN ('text', 'image', 'voiceNote', 'voice_note', 'location') THEN
    RAISE EXCEPTION 'Invalid message type.';
  END IF;

  IF p_media_url IS NOT NULL AND TRIM(p_media_url) <> '' THEN
    IF NOT public.is_valid_media_url(p_media_url, FALSE, 'chats', v_uid) THEN
      RAISE EXCEPTION 'Invalid or unauthorized message media_url.';
    END IF;
  END IF;

  IF p_reply_to IS NOT NULL THEN
    IF jsonb_typeof(p_reply_to) <> 'object' OR pg_column_size(p_reply_to) > 1536 THEN
      RAISE EXCEPTION 'Invalid message reply_to payload.';
    END IF;
  END IF;

  SELECT
    CASE WHEN m.user1_id = v_uid THEN m.user2_id ELSE m.user1_id END,
    m.user1_deleted_at,
    m.user2_deleted_at
  INTO v_peer_id, v_u1_del, v_u2_del
  FROM public.matches m
  WHERE m.id = p_match_id
    AND (m.user1_id = v_uid OR m.user2_id = v_uid);

  IF v_peer_id IS NULL THEN
    RAISE EXCEPTION 'Unauthorized: Not a participant in this match.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = v_uid AND b.blocked_id = v_peer_id)
       OR (b.blocker_id = v_peer_id AND b.blocked_id = v_uid)
  ) THEN
    RAISE EXCEPTION 'Cannot send messages to a blocked user.';
  END IF;

  v_now := GREATEST(
    NOW(),
    COALESCE(v_u1_del, '-infinity'::timestamptz) + INTERVAL '1 millisecond',
    COALESCE(v_u2_del, '-infinity'::timestamptz) + INTERVAL '1 millisecond'
  );

  INSERT INTO public.messages (
    match_id, sender_id, text, type, media_url, duration_seconds,
    reply_to, reactions, is_read, is_deleted, is_starred, created_at
  )
  VALUES (
    p_match_id, v_uid, v_text, v_type, p_media_url, p_duration_seconds,
    p_reply_to, '{}'::jsonb, FALSE, FALSE, FALSE, v_now
  )
  RETURNING id INTO v_msg_id;

  UPDATE public.matches
  SET last_message = jsonb_build_object(
    'text', v_text,
    'sender_id', v_uid,
    'created_at', v_now,
    'is_read', FALSE,
    'type', v_type
  )
  WHERE id = p_match_id;

  RETURN v_msg_id;
END;
$$;

REVOKE ALL ON FUNCTION public.send_direct_message(UUID, TEXT, TEXT, TEXT, INT, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_direct_message(UUID, TEXT, TEXT, TEXT, INT, JSONB) TO authenticated;

CREATE OR REPLACE FUNCTION public.mark_match_messages_read(p_match_id UUID)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public, auth, private
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_deleted_at TIMESTAMPTZ;
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() THEN
    RETURN;
  END IF;

  SELECT CASE WHEN m.user1_id = v_uid THEN m.user1_deleted_at ELSE m.user2_deleted_at END
  INTO v_deleted_at
  FROM public.matches m
  WHERE m.id = p_match_id
    AND (m.user1_id = v_uid OR m.user2_id = v_uid);

  IF NOT FOUND THEN
    RETURN;
  END IF;

  UPDATE public.messages
  SET is_read = TRUE
  WHERE match_id = p_match_id
    AND sender_id <> v_uid
    AND is_read = FALSE
    AND (v_deleted_at IS NULL OR created_at > v_deleted_at);

  UPDATE public.matches
  SET last_message = jsonb_set(last_message, '{is_read}', 'true'::jsonb)
  WHERE id = p_match_id
    AND last_message IS NOT NULL
    AND (last_message->>'sender_id') IS DISTINCT FROM v_uid::text
    AND COALESCE((last_message->>'is_read')::boolean, FALSE) = FALSE
    AND (
      v_deleted_at IS NULL
      OR COALESCE((last_message->>'created_at')::timestamptz, NOW()) > v_deleted_at
    );
END;
$$;

REVOKE ALL ON FUNCTION public.mark_match_messages_read(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_match_messages_read(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.delete_chat_for_me(p_match_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, private
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  m RECORD;
  v_peer_id UUID;
  v_peer_deleted BOOLEAN := FALSE;
  v_latest_msg_at TIMESTAMPTZ;
  v_cutoff TIMESTAMPTZ;
  v_u1_del TIMESTAMPTZ;
  v_u2_del TIMESTAMPTZ;
  v_min_del TIMESTAMPTZ;
  v_has_media BOOLEAN := FALSE;
  v_has_newer BOOLEAN := FALSE;
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() THEN
    RAISE EXCEPTION 'Account is restricted or inactive.';
  END IF;

  SELECT * INTO m
  FROM public.matches
  WHERE id = p_match_id
    AND (user1_id = v_uid OR user2_id = v_uid)
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'action', 'not_found',
      'purge_r2', FALSE,
      'hard_deleted', FALSE
    );
  END IF;

  v_peer_id := CASE WHEN m.user1_id = v_uid THEN m.user2_id ELSE m.user1_id END;

  SELECT NOT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.id = v_peer_id
      AND COALESCE(u.is_deleted, FALSE) = FALSE
  ) INTO v_peer_deleted;

  IF NOT v_peer_deleted AND EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = v_uid AND b.blocked_id = v_peer_id)
       OR (b.blocker_id = v_peer_id AND b.blocked_id = v_uid)
  ) THEN
    RETURN jsonb_build_object(
      'action', 'not_found',
      'purge_r2', FALSE,
      'hard_deleted', FALSE
    );
  END IF;

  SELECT MAX(created_at) INTO v_latest_msg_at
  FROM public.messages
  WHERE match_id = p_match_id;

  v_cutoff := GREATEST(
    NOW(),
    COALESCE(v_latest_msg_at, '-infinity'::timestamptz),
    COALESCE((m.last_message->>'created_at')::timestamptz, '-infinity'::timestamptz)
  );

  IF m.user1_id = v_uid THEN
    v_u1_del := v_cutoff;
    v_u2_del := m.user2_deleted_at;
  ELSE
    v_u1_del := m.user1_deleted_at;
    v_u2_del := v_cutoff;
  END IF;

  PERFORM set_config('app.bypass_match_check', 'true', true);

  UPDATE public.matches
  SET user1_deleted_at = v_u1_del,
      user2_deleted_at = v_u2_del
  WHERE id = p_match_id;

  IF v_peer_deleted THEN
    SELECT EXISTS (
      SELECT 1 FROM public.messages
      WHERE match_id = p_match_id
        AND media_url IS NOT NULL
        AND TRIM(media_url) <> ''
    ) INTO v_has_media;

    IF v_has_media THEN
      UPDATE public.matches SET last_message = NULL WHERE id = p_match_id;
      PERFORM set_config('app.bypass_match_check', '', true);
      RETURN jsonb_build_object(
        'action', 'deleted_for_self',
        'deleted_at', v_cutoff,
        'purge_r2', TRUE,
        'hard_deleted', FALSE
      );
    ELSE
      DELETE FROM public.messages WHERE match_id = p_match_id;
      DELETE FROM public.matches WHERE id = p_match_id;
      PERFORM set_config('app.bypass_match_check', '', true);
      RETURN jsonb_build_object(
        'action', 'hard_deleted',
        'deleted_at', v_cutoff,
        'purge_r2', FALSE,
        'hard_deleted', TRUE
      );
    END IF;
  END IF;

  IF v_u1_del IS NOT NULL AND v_u2_del IS NOT NULL THEN
    v_min_del := LEAST(v_u1_del, v_u2_del);

    SELECT EXISTS (
      SELECT 1 FROM public.messages
      WHERE match_id = p_match_id
        AND created_at <= v_min_del
        AND media_url IS NOT NULL
        AND TRIM(media_url) <> ''
    ) INTO v_has_media;

    SELECT EXISTS (
      SELECT 1 FROM public.messages
      WHERE match_id = p_match_id
        AND created_at > v_min_del
    ) INTO v_has_newer;

    IF NOT v_has_media THEN
      DELETE FROM public.messages
      WHERE match_id = p_match_id
        AND created_at <= v_min_del;

      IF NOT v_has_newer THEN
        UPDATE public.matches SET last_message = NULL WHERE id = p_match_id;
      END IF;

      PERFORM set_config('app.bypass_match_check', '', true);
      RETURN jsonb_build_object(
        'action', 'purged_both_sides',
        'deleted_at', v_cutoff,
        'purge_r2', FALSE,
        'hard_deleted', FALSE
      );
    ELSE
      PERFORM set_config('app.bypass_match_check', '', true);
      RETURN jsonb_build_object(
        'action', 'deleted_for_self',
        'deleted_at', v_cutoff,
        'purge_r2', TRUE,
        'hard_deleted', FALSE
      );
    END IF;
  END IF;

  PERFORM set_config('app.bypass_match_check', '', true);
  RETURN jsonb_build_object(
    'action', 'hidden_for_self',
    'deleted_at', v_cutoff,
    'purge_r2', FALSE,
    'hard_deleted', FALSE
  );
END;
$$;

REVOKE ALL ON FUNCTION public.delete_chat_for_me(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_chat_for_me(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.purge_deleted_chat_data(p_match_id UUID)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, private
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  m RECORD;
  v_peer_id UUID;
  v_peer_deleted BOOLEAN := FALSE;
  v_min_del TIMESTAMPTZ;
  v_has_newer BOOLEAN := FALSE;
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() THEN
    RETURN;
  END IF;

  SELECT * INTO m
  FROM public.matches
  WHERE id = p_match_id
    AND (user1_id = v_uid OR user2_id = v_uid)
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  v_peer_id := CASE WHEN m.user1_id = v_uid THEN m.user2_id ELSE m.user1_id END;
  SELECT NOT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.id = v_peer_id
      AND COALESCE(u.is_deleted, FALSE) = FALSE
  ) INTO v_peer_deleted;

  IF NOT v_peer_deleted AND EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = v_uid AND b.blocked_id = v_peer_id)
       OR (b.blocker_id = v_peer_id AND b.blocked_id = v_uid)
  ) THEN
    RETURN;
  END IF;

  PERFORM set_config('app.bypass_match_check', 'true', true);

  IF v_peer_deleted THEN
    DELETE FROM public.messages WHERE match_id = p_match_id;
    DELETE FROM public.matches WHERE id = p_match_id;
  ELSIF m.user1_deleted_at IS NOT NULL AND m.user2_deleted_at IS NOT NULL THEN
    v_min_del := LEAST(m.user1_deleted_at, m.user2_deleted_at);
    DELETE FROM public.messages
    WHERE match_id = p_match_id
      AND created_at <= v_min_del;

    SELECT EXISTS (
      SELECT 1 FROM public.messages
      WHERE match_id = p_match_id
        AND created_at > v_min_del
    ) INTO v_has_newer;

    IF NOT v_has_newer AND COALESCE((m.last_message->>'created_at')::timestamptz, v_min_del) <= v_min_del THEN
      UPDATE public.matches SET last_message = NULL WHERE id = p_match_id;
    END IF;
  END IF;

  PERFORM set_config('app.bypass_match_check', '', true);
END;
$$;

REVOKE ALL ON FUNCTION public.purge_deleted_chat_data(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.purge_deleted_chat_data(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.toggle_message_reaction(
  p_message_id UUID,
  p_emoji TEXT,
  p_is_room BOOLEAN DEFAULT FALSE
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, private
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_uid_text TEXT;
  v_emoji TEXT := LEFT(TRIM(COALESCE(p_emoji, '')), 16);
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() OR p_message_id IS NULL OR v_emoji = '' THEN
    RETURN;
  END IF;
  v_uid_text := v_uid::text;

  PERFORM set_config('app.allow_reaction_update', 'true', true);

  IF p_is_room THEN
    UPDATE public.proximity_room_messages prm
    SET reactions = CASE
      WHEN COALESCE(prm.reactions, '{}'::jsonb)->>v_uid_text = v_emoji
        THEN COALESCE(prm.reactions, '{}'::jsonb) - v_uid_text
      ELSE jsonb_set(COALESCE(prm.reactions, '{}'::jsonb), ARRAY[v_uid_text], to_jsonb(v_emoji), TRUE)
    END
    WHERE prm.id = p_message_id
      AND private.is_user_in_room_range(prm.room_id, v_uid)
      AND NOT EXISTS (
        SELECT 1 FROM public.blocks b
        WHERE (b.blocker_id = v_uid AND b.blocked_id = prm.sender_id)
           OR (b.blocker_id = prm.sender_id AND b.blocked_id = v_uid)
      );
  ELSE
    UPDATE public.messages msg
    SET reactions = CASE
      WHEN COALESCE(msg.reactions, '{}'::jsonb)->>v_uid_text = v_emoji
        THEN COALESCE(msg.reactions, '{}'::jsonb) - v_uid_text
      ELSE jsonb_set(COALESCE(msg.reactions, '{}'::jsonb), ARRAY[v_uid_text], to_jsonb(v_emoji), TRUE)
    END
    WHERE msg.id = p_message_id
      AND EXISTS (
        SELECT 1 FROM public.matches m
        WHERE m.id = msg.match_id
          AND (
            (m.user1_id = v_uid AND (m.user1_deleted_at IS NULL OR msg.created_at > m.user1_deleted_at))
            OR
            (m.user2_id = v_uid AND (m.user2_deleted_at IS NULL OR msg.created_at > m.user2_deleted_at))
          )
          AND NOT EXISTS (
            SELECT 1 FROM public.blocks b
            WHERE (b.blocker_id = m.user1_id AND b.blocked_id = m.user2_id)
               OR (b.blocker_id = m.user2_id AND b.blocked_id = m.user1_id)
          )
      );
  END IF;

  PERFORM set_config('app.allow_reaction_update', '', true);
END;
$$;

REVOKE ALL ON FUNCTION public.toggle_message_reaction(UUID, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.toggle_message_reaction(UUID, TEXT, BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.cleanup_stale_ephemeral_data()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  DELETE FROM public.proximity_rooms
  WHERE COALESCE(is_global, FALSE) = FALSE
    AND created_at < (NOW() - INTERVAL '48 hours');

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

-- Automatically schedule ephemeral pruning every 6 hours if `pg_cron` is enabled
-- in Supabase Dashboard -> Database -> Extensions -> pg_cron.
-- Tip: To also prune R2 objects from expired rooms/chats automatically, apply
-- `r2-lifecycle.json` to your Cloudflare R2 bucket or schedule an external cron
-- calling the `r2-presign` `cleanup_expired_room_media` action.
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

-- Drop deprecated `public` helper definitions once all policies and RPCs use `private.*`.
DROP FUNCTION IF EXISTS public.is_active_user();
DROP FUNCTION IF EXISTS public.is_user_in_room_range(UUID, UUID);
DROP FUNCTION IF EXISTS public.consume_rate_limit(TEXT, INT, INT);
