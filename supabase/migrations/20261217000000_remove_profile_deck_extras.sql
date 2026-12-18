-- =============================================================================
-- AroundU — Remove Profile Deck extras
-- Run this in Supabase Dashboard -> SQL Editor -> New query -> Run.
-- It is idempotent: safe to run more than once.
--
-- Removes the optional text columns added by the profile-deck migration:
--   about_me, prompt_question, prompt_answer, favorite_song, favorite_movie,
--   favorite_food, currently, looking_for, occupation
-- and updates the RPCs to no longer return them.
-- =============================================================================

-- 1. Drop the CHECK constraint for looking_for first (if it exists)
ALTER TABLE public.users DROP CONSTRAINT IF EXISTS users_looking_for_check;

-- 2. Drop the columns
ALTER TABLE public.users DROP COLUMN IF EXISTS about_me;
ALTER TABLE public.users DROP COLUMN IF EXISTS prompt_question;
ALTER TABLE public.users DROP COLUMN IF EXISTS prompt_answer;
ALTER TABLE public.users DROP COLUMN IF EXISTS favorite_song;
ALTER TABLE public.users DROP COLUMN IF EXISTS favorite_movie;
ALTER TABLE public.users DROP COLUMN IF EXISTS favorite_food;
ALTER TABLE public.users DROP COLUMN IF EXISTS currently;
ALTER TABLE public.users DROP COLUMN IF EXISTS looking_for;
ALTER TABLE public.users DROP COLUMN IF EXISTS occupation;

-- 3. Update validate_user_write trigger to remove deck column validations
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

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.validate_user_write() FROM PUBLIC, anon, authenticated;

-- 4. get_nearby_users: remove deck columns from return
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
    u.last_active
  FROM public.users u
  WHERE u.id <> v_uid
    AND u.is_profile_completed = TRUE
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

-- 5. get_profiles_summary: remove deck columns from return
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
  last_active TIMESTAMPTZ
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
    END::TIMESTAMPTZ AS last_active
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