-- =============================================================================
-- AroundU — Fix NULL locations and selective discovery visibility
-- Run this in Supabase Dashboard -> SQL Editor -> New query -> Run.
-- It is idempotent: safe to run more than once.
--
-- Fixes:
-- 1. `private.is_active_user()` now accepts accounts that are verified in the
--    users table (`is_email_verified = TRUE`) even if the auth.users row has
--    no `email_confirmed_at` timestamp. Before, those accounts were treated
--    as inactive: get_nearby_users returned nothing for them, other users
--    could not load their profile, and their own row UPDATE (location write)
--    was silently skipped by RLS, leaving `users.location` NULL.
-- 2. `get_nearby_users` always anchors on the requested device position.
--    Before, when the caller's stored location was more than 2500 m away
--    (stale/NULL update after moving), the server anchored on the old stored
--    location and only returned users near that old spot. The app then
--    filtered by the real device position, so nearby users disappeared for
--    that user only. The 2500 m margin is no longer needed.
-- =============================================================================

-- 1. Active-user check used by RLS and all discovery RPCs -------------------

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
      AND (
        au.email_confirmed_at IS NOT NULL
        OR COALESCE(u.is_email_verified, FALSE) = TRUE
      )
  );
$$;

REVOKE ALL ON FUNCTION private.is_active_user() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_active_user() TO authenticated, service_role;

-- 2. get_nearby_users: anchor on device position, no limit/order/cutoff -----

DROP FUNCTION IF EXISTS public.get_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, UUID);

CREATE FUNCTION public.get_nearby_users(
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
  photos TEXT[],
  profile_picture TEXT,
  likes_count INT,
  lat_val DOUBLE PRECISION,
  lng_val DOUBLE PRECISION,
  distance_meters DOUBLE PRECISION,
  last_active TIMESTAMPTZ
)
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = public, auth, extensions, private
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_radius_km DOUBLE PRECISION := LEAST(GREATEST(COALESCE(radius_in_km, 1.0), 0.1), 5.0);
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

  -- Always use the requested device position. A stale stored location must
  -- never pull the search anchor away from where the user really is.
  v_anchor := extensions.ST_SetSRID(extensions.ST_MakePoint(lng, lat), 4326)::extensions.geography;

  -- No ORDER BY and no LIMIT: the client sorts with a min-heap and filters the
  -- exact range from the device position.
  RETURN QUERY
  SELECT
    u.id,
    u.name,
    u.age,
    u.bio,
    u.gender,
    u.photos,
    u.profile_picture,
    COALESCE(u.likes_count, 0) AS likes_count,
    extensions.ST_Y(u.location::extensions.geometry) AS lat_val,
    extensions.ST_X(u.location::extensions.geometry) AS lng_val,
    extensions.ST_Distance(u.location, v_anchor) AS distance_meters,
    u.last_active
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
    AND extensions.ST_DWithin(u.location, v_anchor, v_radius_km * 1000.0)
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = v_uid AND b.blocked_id = u.id)
         OR (b.blocker_id = u.id AND b.blocked_id = v_uid)
    );
END;
$$;

REVOKE ALL ON FUNCTION public.get_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, UUID) TO authenticated;
