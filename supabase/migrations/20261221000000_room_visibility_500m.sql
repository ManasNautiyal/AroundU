-- Room visibility and radius rules (500 m local chats).
--
-- Rules shared with the app:
-- 1. Room active radius is fixed at 500 m for all new rooms.
-- 2. A room is listed when it is within min(500 m, radius + 350 m) of the
--    device position. The server list and the client list use the same rule.
-- 3. A user can stay in a room within radius + 350 m. This matches the room
--    screen and the existing private.is_user_in_room_range rule.
-- 4. An owner's room is removed when the owner's saved position is farther
--    than radius + 350 m from the room.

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

  -- New rooms are fixed at exactly 500 m. Existing rooms keep their stored
  -- radius (migrated rows already have 500 m or are grandfathered).
  IF TG_OP = 'INSERT' THEN
    NEW.radius_in_meters := 500.0;
  ELSIF NEW.radius_in_meters IS DISTINCT FROM OLD.radius_in_meters
     AND NEW.radius_in_meters IS NOT NULL
     AND NEW.radius_in_meters <> 500.0 THEN
    RAISE EXCEPTION 'Room radius must be fixed at 500 m.';
  END IF;

  RETURN NEW;
END;
$$;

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
      COALESCE(radius_in_meters, 500.0) + 350.0
    );

  RETURN NEW;
END;
$$;
