-- =============================================================================
-- AroundU — Date of Birth (immutable once set) and Male/Female Gender
-- Run this in Supabase Dashboard -> SQL Editor -> New query -> Run.
-- It is idempotent: safe to run more than once.
-- =============================================================================

-- 1. Add the private date_of_birth column (only read for the user's own profile).
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS date_of_birth DATE;

-- 2. Replace validate_user_write FIRST (keeps the mandatory profile picture
--    rules from 20261216120000 and adds gender + date_of_birth rules).
CREATE OR REPLACE FUNCTION public.validate_user_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_photo TEXT;
  v_age INT;
BEGIN
  IF COALESCE(NEW.is_ghost_mode, FALSE) = TRUE THEN
    NEW.location := NULL;
  ELSIF NEW.location IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.location IS DISTINCT FROM OLD.location) THEN
    NEW.location := public.fuzz_geography_point(NEW.location);
  END IF;

  -- Age is always stored in whole years, calculated from date of birth.
  IF NEW.date_of_birth IS NOT NULL THEN
    NEW.age := date_part('year', age(CURRENT_DATE, NEW.date_of_birth))::INT;
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.age IS DISTINCT FROM OLD.age) AND NEW.age IS NOT NULL THEN
    IF NEW.age < 13 OR NEW.age > 100 THEN
      RAISE EXCEPTION 'Age must be between 13 and 100.';
    END IF;
  END IF;

  -- Date of birth can be set once (while empty) and never changed afterwards.
  IF TG_OP = 'UPDATE'
     AND OLD.date_of_birth IS NOT NULL
     AND NEW.date_of_birth IS DISTINCT FROM OLD.date_of_birth THEN
    RAISE EXCEPTION 'Date of birth cannot be changed once entered.';
  END IF;

  IF NEW.date_of_birth IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.date_of_birth IS DISTINCT FROM OLD.date_of_birth) THEN
    IF NEW.date_of_birth > CURRENT_DATE THEN
      RAISE EXCEPTION 'Date of birth cannot be in the future.';
    END IF;
    v_age := date_part('year', age(CURRENT_DATE, NEW.date_of_birth))::INT;
    IF v_age < 13 THEN
      RAISE EXCEPTION 'You must be at least 13 years old to join AroundU.';
    END IF;
    IF v_age > 100 THEN
      RAISE EXCEPTION 'Please enter a valid date of birth.';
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

  -- Gender is only Male or Female (NULL allowed for legacy rows until set).
  IF (TG_OP = 'INSERT' OR NEW.gender IS DISTINCT FROM OLD.gender) THEN
    IF NEW.gender IS NOT NULL AND trim(NEW.gender) = '' THEN
      NEW.gender := NULL;
    ELSIF NEW.gender IS NOT NULL THEN
      NEW.gender := lower(trim(NEW.gender));
      IF NEW.gender NOT IN ('male', 'female') THEN
        RAISE EXCEPTION 'Gender must be Male or Female.';
      END IF;
    END IF;
  END IF;

  IF (TG_OP = 'INSERT' OR NEW.photos IS DISTINCT FROM OLD.photos)
     AND COALESCE(cardinality(NEW.photos), 0) > 10 THEN
    RAISE EXCEPTION 'Too many profile photos.';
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

  -- Mandatory pictures for a completed profile: a non-empty, user-chosen
  -- profile_picture plus at least one photo. Deleted/scrubbed accounts are exempt.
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

REVOKE ALL ON FUNCTION public.validate_user_write() FROM PUBLIC, anon, authenticated;

-- 3. Gender is only 'male' or 'female' (NULL allowed for legacy accounts until set).
ALTER TABLE public.users ALTER COLUMN gender DROP DEFAULT;

-- Normalize existing rows. The write trigger is paused for these cleanup
-- updates so legacy completed profiles that are missing pictures do not block
-- the cleanup (the app already forces those back through profile setup).
-- The trigger is always re-enabled, even if an update fails.
DO $$
BEGIN
  EXECUTE 'ALTER TABLE public.users DISABLE TRIGGER trg_validate_user_write';
  BEGIN
    UPDATE public.users
    SET gender = lower(trim(gender))
    WHERE gender IS NOT NULL
      AND lower(trim(gender)) IN ('male', 'female')
      AND gender IS DISTINCT FROM lower(trim(gender));

    UPDATE public.users
    SET gender = NULL
    WHERE gender IS NOT NULL
      AND lower(trim(gender)) NOT IN ('male', 'female');

    -- Keep stored age (whole years) in sync with date of birth.
    UPDATE public.users
    SET age = date_part('year', age(CURRENT_DATE, date_of_birth))::INT
    WHERE date_of_birth IS NOT NULL
      AND age IS DISTINCT FROM date_part('year', age(CURRENT_DATE, date_of_birth))::INT;
  EXCEPTION WHEN OTHERS THEN
    EXECUTE 'ALTER TABLE public.users ENABLE TRIGGER trg_validate_user_write';
    RAISE;
  END;
  EXECUTE 'ALTER TABLE public.users ENABLE TRIGGER trg_validate_user_write';
END;
$$;

-- 4. Make sure the trigger exists and points at the updated function.
DROP TRIGGER IF EXISTS trg_validate_user_write ON public.users;
CREATE TRIGGER trg_validate_user_write
  BEFORE INSERT OR UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.validate_user_write();
