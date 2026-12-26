-- Limit proximity chat rooms to 1 active non-global room per user.
-- Run this in Supabase Dashboard -> SQL Editor -> New query -> Run.
-- It is idempotent: safe to run more than once.

-- Keep only the newest non-global room per creator before adding the unique
-- index so migrating existing databases succeeds cleanly.
DELETE FROM public.proximity_rooms a
USING public.proximity_rooms b
WHERE a.creator_id = b.creator_id
  AND COALESCE(a.is_global, FALSE) = FALSE
  AND COALESCE(b.is_global, FALSE) = FALSE
  AND (
    COALESCE(a.created_at, TIMESTAMPTZ '-infinity') < COALESCE(b.created_at, TIMESTAMPTZ '-infinity')
    OR (
      COALESCE(a.created_at, TIMESTAMPTZ '-infinity') = COALESCE(b.created_at, TIMESTAMPTZ '-infinity')
      AND a.id < b.id
    )
  );

CREATE UNIQUE INDEX IF NOT EXISTS idx_proximity_rooms_one_per_creator
  ON public.proximity_rooms (creator_id)
  WHERE COALESCE(is_global, FALSE) = FALSE;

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

  IF COALESCE(NEW.is_global, FALSE) = FALSE
     AND (
       TG_OP = 'INSERT'
       OR NEW.creator_id IS DISTINCT FROM OLD.creator_id
       OR COALESCE(OLD.is_global, FALSE) = TRUE
     )
     AND EXISTS (
       SELECT 1
       FROM public.proximity_rooms r
       WHERE r.creator_id = NEW.creator_id
         AND COALESCE(r.is_global, FALSE) = FALSE
         AND r.id IS DISTINCT FROM NEW.id
     ) THEN
    RAISE EXCEPTION 'You can only create 1 chat room at a time. Delete your existing room first.';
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

REVOKE ALL ON FUNCTION public.validate_proximity_room_write() FROM PUBLIC, anon, authenticated;
