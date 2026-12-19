-- =============================================================================
-- AroundU — Discover returns every user within range
-- Recreates the 4-arg get_nearby_users RPC so the app gets every visible user
-- in the 5 km discovery range. No ORDER BY, no LIMIT, no 30-day cutoff.
-- The app sorts nearest-first on the device with a min-heap and applies the
-- exact 5 km range against the device position.
-- Run this in Supabase Dashboard -> SQL Editor -> New query -> Run.
-- It is idempotent: safe to run more than once.
-- =============================================================================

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

  -- No ORDER BY and no LIMIT: the client sorts with a min-heap and filters the
  -- exact range from the device position. The extra 2500 m margin covers the
  -- anchor offset above so no user inside the range is dropped.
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
    AND TRIM(u.name) <> ''
    AND u.is_ghost_mode = FALSE
    AND u.is_deleted = FALSE
    AND COALESCE(u.is_banned, FALSE) = FALSE
    AND u.location IS NOT NULL
    AND extensions.ST_DWithin(u.location, v_anchor, v_radius_km * 1000.0 + 2500.0)
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = v_uid AND b.blocked_id = u.id)
         OR (b.blocker_id = u.id AND b.blocked_id = v_uid)
    );
END;
$$;

REVOKE ALL ON FUNCTION public.get_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, UUID) TO authenticated;
