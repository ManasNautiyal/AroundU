-- ==============================================================================
-- AroundU Scalability & Cost Optimization Migration (Idempotent)
-- Safe to run on an existing AroundU Supabase database in SQL Editor.
-- Preserves all existing RPC signatures, RLS semantics, and client behavior.
-- ==============================================================================

-- 1. Partial & Composite Indexes for High-Selectivity Queries
-- Keeps the hot discovery index compact by indexing only active, complete,
-- non-ghost, non-deleted, non-banned profiles.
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

-- Complementary indexes for bidirectional social queries & Realtime filter evaluation
CREATE INDEX IF NOT EXISTS idx_likes_sender_id
  ON public.likes (sender_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_connection_requests_sender_status
  ON public.connection_requests (sender_id, status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_connection_requests_receiver_status
  ON public.connection_requests (receiver_id, status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_matches_user1_created
  ON public.matches (user1_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_matches_user2_created
  ON public.matches (user2_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_proximity_rooms_created_at
  ON public.proximity_rooms (created_at DESC);

CREATE INDEX IF NOT EXISTS idx_reports_status_created_at
  ON public.reports (status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_messages_match_unread
  ON public.messages (match_id)
  WHERE is_read = FALSE;

-- 1b. Trim WAL & Realtime Replication Overhead
-- Only tables subscribed with non-PK Realtime DELETE filters need REPLICA IDENTITY FULL.
-- `users` uses PostGIS polling (not Realtime), `proximity_rooms` filters by PK `id`,
-- and `reports` uses an unfiltered admin stream.
ALTER TABLE public.users REPLICA IDENTITY DEFAULT;
ALTER TABLE public.proximity_rooms REPLICA IDENTITY DEFAULT;
ALTER TABLE public.reports REPLICA IDENTITY DEFAULT;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'users'
  ) THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.users;
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'Skipping supabase_realtime drop for users: %', SQLERRM;
END;
$$;

-- 2. Optimized get_nearby_users RPC (Backward-compatible signature & return schema)
-- Excludes abandoned/inactive profiles older than 30 days while using the partial
-- GIST index and bounding result count to 100.
CREATE OR REPLACE FUNCTION public.get_nearby_users(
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
  last_active TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SET search_path = public, extensions
AS $$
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
    ST_Y(u.location::geometry) AS lat_val,
    ST_X(u.location::geometry) AS lng_val,
    ST_Distance(
      u.location,
      ST_SetSRID(ST_MakePoint(lng, lat), 4326)::geography
    ) AS distance_meters,
    u.last_active
  FROM public.users u
  WHERE u.id != requesting_user_id
    AND u.is_profile_completed = TRUE
    AND TRIM(u.name) <> ''
    AND u.is_ghost_mode = FALSE
    AND u.is_deleted = FALSE
    AND COALESCE(u.is_banned, FALSE) = FALSE
    AND u.location IS NOT NULL
    AND u.last_active > (NOW() - INTERVAL '30 days')
    AND ST_DWithin(
      u.location,
      ST_SetSRID(ST_MakePoint(lng, lat), 4326)::geography,
      radius_in_km * 1000
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = requesting_user_id AND b.blocked_id = u.id)
         OR (b.blocker_id = u.id AND b.blocked_id = requesting_user_id)
    )
  ORDER BY distance_meters ASC
  LIMIT 100;
$$;

-- 3. Batched Public Profile Lookup & Atomic Social/Chat RPCs
-- Eliminates N+1 profile queries and multi-roundtrip client writes.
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
  last_active TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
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
    COALESCE(u.is_ghost_mode, FALSE) AS is_ghost_mode,
    COALESCE(u.is_deleted, FALSE) AS is_deleted,
    COALESCE(u.is_banned, FALSE) AS is_banned,
    COALESCE(u.is_profile_completed, FALSE) AS is_profile_completed,
    u.last_active
  FROM public.users u
  WHERE u.id = ANY(p_user_ids)
  LIMIT 200;
$$;

REVOKE ALL ON FUNCTION public.get_profiles_summary(UUID[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_profiles_summary(UUID[]) TO authenticated;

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
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF p_target_user_id IS NULL OR p_target_user_id = v_uid THEN
    RETURN FALSE;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = v_uid AND b.blocked_id = p_target_user_id)
       OR (b.blocker_id = p_target_user_id AND b.blocked_id = v_uid)
  ) THEN
    RETURN FALSE;
  END IF;

  INSERT INTO public.likes (sender_id, receiver_id, created_at)
  VALUES (v_uid, p_target_user_id, NOW())
  ON CONFLICT (sender_id, receiver_id) DO NOTHING;

  SELECT EXISTS (
    SELECT 1 FROM public.likes l
    WHERE l.sender_id = p_target_user_id
      AND l.receiver_id = v_uid
  ) INTO v_is_mutual;

  IF v_is_mutual THEN
    v_u1 := LEAST(v_uid, p_target_user_id);
    v_u2 := GREATEST(v_uid, p_target_user_id);

    INSERT INTO public.matches (user1_id, user2_id, created_at)
    VALUES (v_u1, v_u2, NOW())
    ON CONFLICT (user1_id, user2_id) DO NOTHING;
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
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF p_target_user_id IS NULL OR p_target_user_id = v_uid THEN
    RAISE EXCEPTION 'Cannot send a connection request to yourself.';
  END IF;

  v_intro := LEFT(TRIM(COALESCE(p_intro_message, '')), 500);
  IF v_intro = '' THEN
    RAISE EXCEPTION 'Intro message cannot be empty.';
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

  INSERT INTO public.connection_requests (sender_id, receiver_id, intro_message, status, created_at)
  VALUES (v_uid, p_target_user_id, v_intro, 'pending', NOW())
  ON CONFLICT (sender_id, receiver_id) DO UPDATE SET
    intro_message = EXCLUDED.intro_message,
    status = 'pending',
    created_at = NOW();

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
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_msg_id UUID;
  v_now TIMESTAMPTZ := NOW();
  v_text TEXT := LEFT(COALESCE(p_text, ''), 2000);
  v_type TEXT := COALESCE(NULLIF(TRIM(p_type), ''), 'text');
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.matches m
    WHERE m.id = p_match_id
      AND (m.user1_id = v_uid OR m.user2_id = v_uid)
  ) THEN
    RAISE EXCEPTION 'Unauthorized: Not a participant in this match.';
  END IF;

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
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.matches m
    WHERE m.id = p_match_id
      AND (m.user1_id = v_uid OR m.user2_id = v_uid)
  ) THEN
    RETURN;
  END IF;

  UPDATE public.messages
  SET is_read = TRUE
  WHERE match_id = p_match_id
    AND sender_id <> v_uid
    AND is_read = FALSE;

  UPDATE public.matches
  SET last_message = jsonb_set(last_message, '{is_read}', 'true'::jsonb)
  WHERE id = p_match_id
    AND last_message IS NOT NULL
    AND (last_message->>'sender_id') IS DISTINCT FROM v_uid::text
    AND COALESCE((last_message->>'is_read')::boolean, FALSE) = FALSE;
END;
$$;

REVOKE ALL ON FUNCTION public.mark_match_messages_read(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_match_messages_read(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.toggle_message_reaction(
  p_message_id UUID,
  p_emoji TEXT,
  p_is_room BOOLEAN DEFAULT FALSE
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_uid_text TEXT;
BEGIN
  IF v_uid IS NULL OR p_message_id IS NULL OR COALESCE(TRIM(p_emoji), '') = '' THEN
    RETURN;
  END IF;
  v_uid_text := v_uid::text;

  IF p_is_room THEN
    UPDATE public.proximity_room_messages
    SET reactions = CASE
      WHEN COALESCE(reactions, '{}'::jsonb)->>v_uid_text = p_emoji
        THEN COALESCE(reactions, '{}'::jsonb) - v_uid_text
      ELSE jsonb_set(COALESCE(reactions, '{}'::jsonb), ARRAY[v_uid_text], to_jsonb(p_emoji), TRUE)
    END
    WHERE id = p_message_id;
  ELSE
    UPDATE public.messages msg
    SET reactions = CASE
      WHEN COALESCE(msg.reactions, '{}'::jsonb)->>v_uid_text = p_emoji
        THEN COALESCE(msg.reactions, '{}'::jsonb) - v_uid_text
      ELSE jsonb_set(COALESCE(msg.reactions, '{}'::jsonb), ARRAY[v_uid_text], to_jsonb(p_emoji), TRUE)
    END
    WHERE msg.id = p_message_id
      AND EXISTS (
        SELECT 1 FROM public.matches m
        WHERE m.id = msg.match_id
          AND (m.user1_id = v_uid OR m.user2_id = v_uid)
      );
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.toggle_message_reaction(UUID, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.toggle_message_reaction(UUID, TEXT, BOOLEAN) TO authenticated;

-- 4. Automated Ephemeral Data Retention Function
-- Deletes expired non-global proximity rooms (> 48h, cascading room messages)
-- and settled connection requests (> 30 days) to prevent unbounded table bloat.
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
END;
$$;

REVOKE ALL ON FUNCTION public.cleanup_stale_ephemeral_data() FROM PUBLIC, anon, authenticated;

-- Schedule daily cleanup automatically if pg_cron is enabled on the Supabase project
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF NOT EXISTS (
      SELECT 1 FROM cron.job WHERE jobname = 'aroundu-daily-ephemeral-cleanup'
    ) THEN
      PERFORM cron.schedule(
        'aroundu-daily-ephemeral-cleanup',
        '15 3 * * *',
        'SELECT public.cleanup_stale_ephemeral_data();'
      );
    END IF;
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'Skipping pg_cron schedule: %', SQLERRM;
END;
$$;
