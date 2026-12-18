-- =============================================================================
-- AroundU — Remove Interests Column
-- Run this in Supabase Dashboard -> SQL Editor -> New query -> Run.
-- It is idempotent: safe to run more than once.
-- =============================================================================

-- 1. Drop the interests column from users table
ALTER TABLE public.users DROP COLUMN IF EXISTS interests;

-- 2. Update validate_user_write trigger to remove interests validation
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

-- 3. Update get_nearby_users RPC to remove interests from return
-- SECURITY: Added auth check to prevent anonymous access (fixes anon_security_definer_function_executable warning)
CREATE OR REPLACE FUNCTION public.get_nearby_users(
    _lat DOUBLE PRECISION,
    _lon DOUBLE PRECISION,
    _radius_km DOUBLE PRECISION DEFAULT 5.0,
    _limit INT DEFAULT 20,
    _exclude_uid UUID DEFAULT NULL,
    _min_age INT DEFAULT NULL,
    _max_age INT DEFAULT NULL,
    _gender TEXT DEFAULT NULL
)
RETURNS SETOF RECORD
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_current_uid UUID := auth.uid();
  v_self_ghost BOOLEAN := FALSE;
  v_self_undercover BOOLEAN := FALSE;
  v_self_gender TEXT;
  v_self_radius DOUBLE PRECISION := 5.0;
  v_self_show_gender BOOLEAN := TRUE;
  v_self_show_distance BOOLEAN := TRUE;
  v_self_location GEOGRAPHY(POINT);
  v_self_location_raw GEOGRAPHY(POINT);
  v_self_birthday DATE;
  v_self_age INT;
  v_self_discovery_radius DOUBLE PRECISION;
BEGIN
  -- SECURITY: Require authenticated user (prevents anon access via PostgREST)
  IF v_current_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  -- Get current user profile for preferences
  SELECT
    COALESCE(is_ghost_mode, FALSE),
    COALESCE(is_undercover, FALSE),
    gender,
    COALESCE(discovery_radius, 5.0),
    COALESCE(show_gender, TRUE),
    COALESCE(show_distance, TRUE),
    location,
    birthday
  INTO
    v_self_ghost,
    v_self_undercover,
    v_self_gender,
    v_self_radius,
    v_self_show_gender,
    v_self_show_distance,
    v_self_location,
    v_self_birthday
  FROM public.users
  WHERE id = v_current_uid;

  IF v_self_birthday IS NOT NULL THEN
    v_self_age := date_part('year', age(v_self_birthday))::INT;
  END IF;

  -- Use self radius if not overridden
  IF _radius_km IS NULL OR _radius_km <= 0 THEN
    v_self_discovery_radius := v_self_radius;
  ELSE
    v_self_discovery_radius := _radius_km;
  END IF;

  RETURN QUERY
  SELECT
    u.id,
    u.name,
    u.bio,
    u.age,
    CASE WHEN u.show_gender = TRUE THEN u.gender ELSE NULL END AS gender,
    u.profile_picture,
    u.photos,
    CASE
      WHEN v_self_location IS NOT NULL AND u.location IS NOT NULL
      THEN ST_Distance(v_self_location, u.location) / 1000.0
      ELSE NULL
    END AS distance_km,
    CASE
      WHEN v_self_location IS NOT NULL AND u.location IS NOT NULL
      THEN ST_Distance(v_self_location, u.location)
      ELSE NULL
    END AS distance_m,
    u.is_ghost_mode,
    u.is_undercover,
    u.likes_count,
    u.created_at,
    u.birthday
  FROM public.users u
  WHERE
    -- Exclude self
    u.id <> COALESCE(_exclude_uid, v_current_uid)
    -- Only active users
    AND u.deleted_at IS NULL
    -- Must have mandatory photos
    AND u.profile_picture IS NOT NULL
    AND u.profile_picture <> ''
    AND u.photos IS NOT NULL
    AND cardinality(u.photos) > 0
    -- Ghost mode users are hidden
    AND u.is_ghost_mode = FALSE
    -- Location filtering
    AND (
      v_self_location IS NULL
      OR u.location IS NULL
      OR ST_DWithin(v_self_location, u.location, v_self_discovery_radius * 1000)
    )
    -- Age filtering
    AND (_min_age IS NULL OR u.age IS NULL OR u.age >= _min_age)
    AND (_max_age IS NULL OR u.age IS NULL OR u.age <= _max_age)
    -- Gender filtering
    AND (_gender IS NULL OR u.gender IS NULL OR u.gender ILIKE _gender)
  ORDER BY
    u.last_active_at DESC NULLS LAST,
    u.created_at DESC
  LIMIT _limit;
END;
$$;

-- 4. Update get_user_profile RPC to remove interests from return
-- SECURITY: Added auth check to prevent anonymous access (fixes anon_security_definer_function_executable warning)
CREATE OR REPLACE FUNCTION public.get_user_profile(
    _target_uid UUID
)
RETURNS TABLE (
    id UUID,
    name TEXT,
    bio TEXT,
    age INT,
    gender TEXT,
    profile_picture TEXT,
    photos TEXT[],
    is_ghost_mode BOOLEAN,
    is_undercover BOOLEAN,
    likes_count INT,
    created_at TIMESTAMPTZ,
    birthday DATE
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_current_uid UUID := auth.uid();
BEGIN
  -- SECURITY: Require authenticated user (prevents anon access via PostgREST)
  IF v_current_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  RETURN QUERY
  SELECT
    u.id,
    u.name,
    u.bio,
    u.age,
    CASE WHEN u.show_gender = TRUE THEN u.gender ELSE NULL END AS gender,
    u.profile_picture,
    u.photos,
    u.is_ghost_mode,
    u.is_undercover,
    u.likes_count,
    u.created_at,
    u.birthday
  FROM public.users u
  WHERE u.id = _target_uid
    AND u.deleted_at IS NULL;
END;
$$;

-- 5. Update get_user_profile_for_admin RPC to remove interests from return
-- SECURITY: Added admin check to prevent non-admin access (fixes anon_security_definer_function_executable warning)
CREATE OR REPLACE FUNCTION public.get_user_profile_for_admin(
    _target_uid UUID
)
RETURNS TABLE (
    id UUID,
    name TEXT,
    bio TEXT,
    age INT,
    gender TEXT,
    profile_picture TEXT,
    photos TEXT[],
    is_ghost_mode BOOLEAN,
    is_undercover BOOLEAN,
    likes_count INT,
    created_at TIMESTAMPTZ,
    deleted_at TIMESTAMPTZ,
    is_banned BOOLEAN,
    ban_reason TEXT,
    last_active_at TIMESTAMPTZ,
    discovery_radius DOUBLE PRECISION,
    show_gender BOOLEAN,
    show_distance BOOLEAN,
    location GEOGRAPHY(POINT),
    birthday DATE,
    email TEXT,
    auth_provider TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_current_uid UUID := auth.uid();
  v_is_admin BOOLEAN;
BEGIN
  -- SECURITY: Require authenticated admin user (prevents anon/non-admin access via PostgREST)
  IF v_current_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  -- Check if current user is admin
  SELECT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.id = v_current_uid
      AND u.is_admin = TRUE
      AND COALESCE(u.is_deleted, FALSE) = FALSE
      AND COALESCE(u.is_banned, FALSE) = FALSE
  ) INTO v_is_admin;

  IF NOT v_is_admin THEN
    RAISE EXCEPTION 'Admin access required.';
  END IF;

  RETURN QUERY
  SELECT
    u.id,
    u.name,
    u.bio,
    u.age,
    u.gender,
    u.profile_picture,
    u.photos,
    u.is_ghost_mode,
    u.is_undercover,
    u.likes_count,
    u.created_at,
    u.deleted_at,
    u.is_banned,
    u.ban_reason,
    u.last_active_at,
    u.discovery_radius,
    u.show_gender,
    u.show_distance,
    u.location,
    u.birthday,
    u.email,
    u.auth_provider
  FROM public.users u
  WHERE u.id = _target_uid;
END;
$$;

-- 6. Update search_users RPC to remove interests from return
-- SECURITY: Added auth check to prevent anonymous access (fixes anon_security_definer_function_executable warning)
CREATE OR REPLACE FUNCTION public.search_users(
    _query TEXT,
    _limit INT DEFAULT 10
)
RETURNS TABLE (
    id UUID,
    name TEXT,
    bio TEXT,
    age INT,
    gender TEXT,
    profile_picture TEXT,
    is_ghost_mode BOOLEAN,
    is_undercover BOOLEAN,
    likes_count INT,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_current_uid UUID := auth.uid();
BEGIN
  -- SECURITY: Require authenticated user (prevents anon access via PostgREST)
  IF v_current_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  RETURN QUERY
  SELECT
    u.id,
    u.name,
    u.bio,
    u.age,
    CASE WHEN u.show_gender = TRUE THEN u.gender ELSE NULL END AS gender,
    u.profile_picture,
    u.is_ghost_mode,
    u.is_undercover,
    u.likes_count,
    u.created_at
  FROM public.users u
  WHERE u.deleted_at IS NULL
    AND u.is_ghost_mode = FALSE
    AND u.name ILIKE '%' || _query || '%'
  ORDER BY u.likes_count DESC, u.created_at DESC
  LIMIT _limit;
END;
$$;

-- SECURITY: Grant execute to authenticated only (not anon) - fixes anon_security_definer_function_executable warnings
REVOKE ALL ON FUNCTION public.get_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, INT, UUID, INT, INT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, INT, UUID, INT, INT, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.get_user_profile(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_user_profile(UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.get_user_profile_for_admin(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_user_profile_for_admin(UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.search_users(TEXT, INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.search_users(TEXT, INT) TO authenticated;