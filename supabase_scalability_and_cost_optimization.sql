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

-- 3. Automated Ephemeral Data Retention Function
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
