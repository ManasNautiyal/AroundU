-- Keep proximity chat rooms active for their full 48-hour lifetime.
--
-- Causes fixed:
-- 1. trg_delete_out_of_range_creator_rooms deleted an owner's room whenever the
--    owner's saved location moved more than radius + 350 m from the room. A GPS
--    jump, network location fix, or short trip removed the room early.
-- 2. get_nearby_proximity_rooms hid the owner's own room when the owner was
--    more than 500 m from the room, so the owner could not see or manage it.
--
-- Rooms are now removed only by a manual delete or by
-- cleanup_stale_ephemeral_data() after 48 hours. Run this in Supabase
-- Dashboard -> SQL Editor -> New query -> Run. It is idempotent.

DROP TRIGGER IF EXISTS trg_delete_out_of_range_creator_rooms ON public.users;
DROP FUNCTION IF EXISTS public.delete_out_of_range_creator_rooms();

DROP FUNCTION IF EXISTS get_nearby_proximity_rooms(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION);
CREATE OR REPLACE FUNCTION get_nearby_proximity_rooms(
  lat DOUBLE PRECISION,
  lng DOUBLE PRECISION,
  radius_meters DOUBLE PRECISION DEFAULT 500.0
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
  v_cap_m DOUBLE PRECISION := LEAST(GREATEST(COALESCE(radius_meters, 500.0), 50.0), 500.0);
  v_anchor extensions.geography;
BEGIN
  IF v_uid IS NULL OR NOT private.is_active_user() THEN
    RETURN;
  END IF;

  IF NOT private.consume_discovery_rate_limit(v_uid, 'nearby_rooms', 45, 300) THEN
    RAISE EXCEPTION 'Rate limit exceeded. Please wait before refreshing nearby rooms.';
  END IF;

  -- Always anchor on the requested device position so the server result
  -- matches the client-side visibility check.
  v_anchor := extensions.ST_SetSRID(extensions.ST_MakePoint(lng, lat), 4326)::extensions.geography;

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
      OR r.creator_id = v_uid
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
