-- ==============================================================================
-- AroundU: Fix PostGIS Extension Schema & Remove Linter Warnings
-- Run this script in Supabase Dashboard -> SQL Editor -> New Query -> Run
-- ==============================================================================

-- 1. Drop postgis from public schema (removes spatial_ref_sys and internal functions from public)
DROP EXTENSION IF EXISTS postgis CASCADE;

-- 2. Enable postgis in the dedicated 'extensions' schema (Supabase Best Practice)
CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;

-- 3. Ensure location columns exist on public application tables
ALTER TABLE public.users 
  ADD COLUMN IF NOT EXISTS location GEOGRAPHY(POINT, 4326);

ALTER TABLE public.proximity_rooms 
  ADD COLUMN IF NOT EXISTS location GEOGRAPHY(POINT, 4326);

-- 4. Re-create spatial GiST indexes for sub-millisecond location queries
CREATE INDEX IF NOT EXISTS users_location_gist 
  ON public.users USING GIST (location);

CREATE INDEX IF NOT EXISTS proximity_rooms_location_gist 
  ON public.proximity_rooms USING GIST (location);

-- 5. Restore Spatial Radar for Proximity Rooms
DROP FUNCTION IF EXISTS public.get_nearby_proximity_rooms(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION);
CREATE OR REPLACE FUNCTION public.get_nearby_proximity_rooms(
  lat DOUBLE PRECISION,
  lng DOUBLE PRECISION,
  radius_meters DOUBLE PRECISION DEFAULT 10000.0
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
LANGUAGE sql
STABLE
SET search_path = public, auth, extensions
AS $$
  SELECT 
    r.id,
    r.creator_id,
    r.title,
    r.topic,
    r.is_global,
    COALESCE(r.radius_in_meters, 500.0) AS radius_in_meters,
    ST_Y(r.location::geometry) AS lat_val,
    ST_X(r.location::geometry) AS lng_val,
    CASE 
      WHEN r.location IS NOT NULL THEN
        ST_Distance(r.location, ST_SetSRID(ST_MakePoint(lng, lat), 4326)::geography)
      ELSE 0.0
    END AS distance_meters,
    r.created_at
  FROM public.proximity_rooms r
  WHERE (
      r.is_global = TRUE
      OR (
        r.location IS NOT NULL 
        AND ST_DWithin(
          r.location,
          ST_SetSRID(ST_MakePoint(lng, lat), 4326)::geography,
          LEAST(radius_meters, COALESCE(r.radius_in_meters, 500.0) + 150.0)
        )
      )
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = r.creator_id
        AND (u.is_deleted = TRUE OR COALESCE(u.is_banned, FALSE) = TRUE)
    )
    AND (
      (select auth.uid()) IS NULL
      OR NOT EXISTS (
        SELECT 1 FROM public.blocks b
        WHERE (b.blocker_id = (select auth.uid()) AND b.blocked_id = r.creator_id)
           OR (b.blocker_id = r.creator_id AND b.blocked_id = (select auth.uid()))
      )
    )
  ORDER BY distance_meters ASC
  LIMIT 50;
$$;

-- 6. Restore Spatial Radar for Nearby Users
DROP FUNCTION IF EXISTS public.get_nearby_users(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, UUID);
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
    ST_Distance(u.location, ST_SetSRID(ST_MakePoint(lng, lat), 4326)::geography) AS distance_meters,
    u.last_active
  FROM public.users u
  WHERE u.id != requesting_user_id
    AND u.is_profile_completed = TRUE
    AND TRIM(u.name) <> ''
    AND u.is_ghost_mode = FALSE
    AND u.is_deleted = FALSE
    AND COALESCE(u.is_banned, FALSE) = FALSE
    AND u.location IS NOT NULL
    AND ST_DWithin(u.location, ST_SetSRID(ST_MakePoint(lng, lat), 4326)::geography, radius_in_km * 1000)
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = requesting_user_id AND b.blocked_id = u.id)
         OR (b.blocker_id = u.id AND b.blocked_id = requesting_user_id)
    )
  ORDER BY distance_meters ASC
  LIMIT 100;
$$;
