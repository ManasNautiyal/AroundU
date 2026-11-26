-- ==============================================================================
-- AroundU: Auto-Delete Proximity Rooms When Owner Moves Out of Range
-- Run this script in Supabase Dashboard -> SQL Editor -> New query -> Run
-- ==============================================================================

CREATE INDEX IF NOT EXISTS idx_proximity_rooms_creator_id
  ON public.proximity_rooms (creator_id);

-- Deletes any non-global proximity room created by a user as soon as their
-- updated location moves outside (radius_in_meters + 150m buffer).
-- The 150m buffer matches the client's ~150m coordinate-fuzzing grid and
-- LocalRoomScreen/get_nearby_proximity_rooms jitter tolerance so stationary
-- creators are not disconnected by fuzzing rounding.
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
    AND NOT ST_DWithin(
      location,
      NEW.location,
      COALESCE(radius_in_meters, 500.0) + 150.0
    );

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.delete_out_of_range_creator_rooms() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_delete_out_of_range_creator_rooms ON public.users;
CREATE TRIGGER trg_delete_out_of_range_creator_rooms
  AFTER UPDATE OF location ON public.users
  FOR EACH ROW
  WHEN (NEW.location IS NOT NULL AND NEW.location IS DISTINCT FROM OLD.location)
  EXECUTE FUNCTION public.delete_out_of_range_creator_rooms();

-- One-time cleanup for any existing rooms whose creator is already out of range.
DELETE FROM public.proximity_rooms r
USING public.users u
WHERE r.creator_id = u.id
  AND u.location IS NOT NULL
  AND COALESCE(r.is_global, FALSE) = FALSE
  AND r.location IS NOT NULL
  AND NOT extensions.ST_DWithin(
    r.location,
    u.location,
    COALESCE(r.radius_in_meters, 500.0) + 150.0
  );
