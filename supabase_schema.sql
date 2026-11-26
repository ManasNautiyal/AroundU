-- ==============================================================================
-- AroundU Complete Supabase Database Schema, PostGIS Radar & RLS Security Rules
-- Run this script in the Supabase Dashboard -> SQL Editor -> New query -> Run
-- ==============================================================================

-- 1. Enable PostGIS Extension in extensions schema (Sub-millisecond Geo Queries)
CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;

-- 2. Users Table (Core Profiles)
CREATE TABLE IF NOT EXISTS public.users (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email TEXT,
  name TEXT NOT NULL DEFAULT '',
  age INT,
  bio TEXT DEFAULT '',
  gender TEXT DEFAULT 'other',
  interests TEXT[] DEFAULT '{}',
  photos TEXT[] DEFAULT '{}',
  profile_picture TEXT DEFAULT '',
  is_profile_completed BOOLEAN DEFAULT FALSE,
  is_ghost_mode BOOLEAN DEFAULT FALSE,
  is_deleted BOOLEAN DEFAULT FALSE,
  is_banned BOOLEAN DEFAULT FALSE,
  discovery_radius DOUBLE PRECISION DEFAULT 5.0,
  is_email_verified BOOLEAN DEFAULT FALSE,
  is_admin BOOLEAN DEFAULT FALSE,
  likes_count INT DEFAULT 0,
  location GEOGRAPHY(POINT, 4326),
  last_active TIMESTAMPTZ DEFAULT NOW(),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.users ADD COLUMN IF NOT EXISTS is_banned BOOLEAN DEFAULT FALSE;
CREATE INDEX IF NOT EXISTS users_location_gist ON public.users USING GIST (location);
CREATE INDEX IF NOT EXISTS users_last_active_idx ON public.users (last_active DESC);
CREATE INDEX IF NOT EXISTS users_discoverable_location_gist
  ON public.users USING GIST (location)
  WHERE is_profile_completed = TRUE
    AND is_ghost_mode = FALSE
    AND is_deleted = FALSE
    AND COALESCE(is_banned, FALSE) = FALSE
    AND location IS NOT NULL;
CREATE INDEX IF NOT EXISTS users_discoverable_last_active_idx
  ON public.users (last_active DESC)
  WHERE is_profile_completed = TRUE
    AND is_ghost_mode = FALSE
    AND is_deleted = FALSE
    AND COALESCE(is_banned, FALSE) = FALSE;

-- 3. Blocks Table
CREATE TABLE IF NOT EXISTS public.blocks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  blocker_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  blocked_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(blocker_id, blocked_id)
);

CREATE INDEX IF NOT EXISTS idx_blocks_blocked_id ON public.blocks(blocked_id);

-- 4. Likes Table
CREATE TABLE IF NOT EXISTS public.likes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  sender_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  receiver_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(sender_id, receiver_id)
);

CREATE INDEX IF NOT EXISTS idx_likes_receiver_id ON public.likes(receiver_id);
CREATE INDEX IF NOT EXISTS idx_likes_sender_id ON public.likes(sender_id, created_at DESC);

-- 5. Connection Requests Table
CREATE TABLE IF NOT EXISTS public.connection_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  sender_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  receiver_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  intro_message TEXT DEFAULT '',
  status TEXT DEFAULT 'pending', -- pending, accepted, rejected
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(sender_id, receiver_id)
);

CREATE INDEX IF NOT EXISTS idx_connection_requests_receiver_id ON public.connection_requests(receiver_id);
CREATE INDEX IF NOT EXISTS idx_connection_requests_sender_status ON public.connection_requests(sender_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_connection_requests_receiver_status ON public.connection_requests(receiver_id, status, created_at DESC);

-- 6. Matches Table
CREATE TABLE IF NOT EXISTS public.matches (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user1_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  user2_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  last_message JSONB,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(user1_id, user2_id)
);

CREATE INDEX IF NOT EXISTS idx_matches_user2_id ON public.matches(user2_id);
CREATE INDEX IF NOT EXISTS idx_matches_user1_created ON public.matches(user1_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_matches_user2_created ON public.matches(user2_id, created_at DESC);

CREATE UNIQUE INDEX IF NOT EXISTS unique_user_pairs_matches 
  ON public.matches (LEAST(user1_id, user2_id), GREATEST(user1_id, user2_id));

-- 7. Messages Table
CREATE TABLE IF NOT EXISTS public.messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  match_id UUID NOT NULL REFERENCES public.matches(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  text TEXT NOT NULL,
  type TEXT DEFAULT 'text',
  media_url TEXT,
  duration_seconds INT,
  reply_to JSONB,
  is_read BOOLEAN DEFAULT FALSE,
  is_starred BOOLEAN DEFAULT FALSE,
  is_deleted BOOLEAN DEFAULT FALSE,
  reactions JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS is_deleted BOOLEAN DEFAULT FALSE;
CREATE INDEX IF NOT EXISTS messages_match_id_idx ON public.messages(match_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_messages_sender_id ON public.messages(sender_id);
CREATE INDEX IF NOT EXISTS idx_messages_match_unread ON public.messages(match_id) WHERE is_read = FALSE;

-- 8. Proximity Public Rooms Table
CREATE TABLE IF NOT EXISTS public.proximity_rooms (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  creator_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  topic TEXT DEFAULT '',
  is_global BOOLEAN DEFAULT FALSE,
  radius_in_meters DOUBLE PRECISION DEFAULT 500.0,
  location GEOGRAPHY(POINT, 4326),
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS proximity_rooms_location_gist ON public.proximity_rooms USING GIST (location);
CREATE INDEX IF NOT EXISTS idx_proximity_rooms_creator_id ON public.proximity_rooms(creator_id);
CREATE INDEX IF NOT EXISTS idx_proximity_rooms_created_at ON public.proximity_rooms(created_at DESC);

-- 9. Proximity Room Messages
CREATE TABLE IF NOT EXISTS public.proximity_room_messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id UUID NOT NULL REFERENCES public.proximity_rooms(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  text TEXT NOT NULL,
  type TEXT DEFAULT 'text',
  media_url TEXT,
  duration_seconds INT,
  reply_to JSONB,
  is_deleted BOOLEAN DEFAULT FALSE,
  reactions JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.proximity_room_messages ADD COLUMN IF NOT EXISTS type TEXT DEFAULT 'text';
ALTER TABLE public.proximity_room_messages ADD COLUMN IF NOT EXISTS media_url TEXT;
ALTER TABLE public.proximity_room_messages ADD COLUMN IF NOT EXISTS duration_seconds INT;
ALTER TABLE public.proximity_room_messages ADD COLUMN IF NOT EXISTS reply_to JSONB;
ALTER TABLE public.proximity_room_messages ADD COLUMN IF NOT EXISTS is_deleted BOOLEAN DEFAULT FALSE;
CREATE INDEX IF NOT EXISTS proximity_room_messages_room_idx ON public.proximity_room_messages(room_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_proximity_room_messages_sender_id ON public.proximity_room_messages(sender_id);

-- 10. Reports Table
CREATE TABLE IF NOT EXISTS public.reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  reporter_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  reported_user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  reason TEXT NOT NULL,
  details TEXT DEFAULT '',
  status TEXT DEFAULT 'pending',
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_reports_reported_user_id ON public.reports(reported_user_id);
CREATE INDEX IF NOT EXISTS idx_reports_reporter_id ON public.reports(reporter_id);
CREATE INDEX IF NOT EXISTS idx_reports_status_created_at ON public.reports(status, created_at DESC);

-- ==============================================================================
-- High-Performance PostGIS Radar Function (Replaces Geoflutterfire+)
-- ==============================================================================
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
    AND u.last_active > (NOW() - INTERVAL '30 days')
    AND ST_DWithin(u.location, ST_SetSRID(ST_MakePoint(lng, lat), 4326)::geography, radius_in_km * 1000)
    AND NOT EXISTS (
      SELECT 1 FROM public.blocks b
      WHERE (b.blocker_id = requesting_user_id AND b.blocked_id = u.id)
         OR (b.blocker_id = u.id AND b.blocked_id = requesting_user_id)
    )
  ORDER BY distance_meters ASC
  LIMIT 100;
$$;

-- ==============================================================================
-- Proximity Rooms Spatial Radar Function
-- ==============================================================================
DROP FUNCTION IF EXISTS get_nearby_proximity_rooms(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION);
CREATE OR REPLACE FUNCTION get_nearby_proximity_rooms(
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

-- ==============================================================================
-- Atomic Account Deletion Function
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.delete_user_account()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  calling_user_id UUID;
BEGIN
  calling_user_id := (select auth.uid());
  IF calling_user_id IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  -- 1. Remove all reports involving the user
  DELETE FROM public.reports 
  WHERE reporter_id = calling_user_id OR reported_user_id = calling_user_id;

  -- 2. Remove all proximity room messages & rooms created by the user
  DELETE FROM public.proximity_room_messages 
  WHERE sender_id = calling_user_id;

  DELETE FROM public.proximity_rooms 
  WHERE creator_id = calling_user_id;

  -- 3. Remove all direct messages sent by the user
  DELETE FROM public.messages 
  WHERE sender_id = calling_user_id;

  -- 4. Remove matches involving the user (and cascaded messages)
  DELETE FROM public.matches 
  WHERE user1_id = calling_user_id OR user2_id = calling_user_id;

  -- 5. Remove connection requests involving the user
  DELETE FROM public.connection_requests 
  WHERE sender_id = calling_user_id OR receiver_id = calling_user_id;

  -- 6. Remove likes involving the user
  DELETE FROM public.likes 
  WHERE sender_id = calling_user_id OR receiver_id = calling_user_id;

  -- 7. Remove blocks involving the user
  DELETE FROM public.blocks 
  WHERE blocker_id = calling_user_id OR blocked_id = calling_user_id;

  -- 8. Delete user profile from public.users
  DELETE FROM public.users 
  WHERE id = calling_user_id;

  -- 9. Finally delete the user from auth.users (cascades sessions, identities, etc.)
  DELETE FROM auth.users 
  WHERE id = calling_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.delete_user_account() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_user_account() TO authenticated;

-- ==============================================================================
-- Provider Conflict Prevention Helper RPC
-- Returns the registration provider ('email', 'google', 'apple', etc.) for an email address.
-- Used to prevent cross-provider collisions and account hijack attempts.
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.get_auth_provider_for_email(lookup_email TEXT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  found_provider TEXT;
  target_id UUID;
  first_provider TEXT;
BEGIN
  IF lookup_email IS NULL OR TRIM(lookup_email) = '' THEN
    RETURN NULL;
  END IF;

  -- 1. Look up user by email in auth.users
  SELECT id, (raw_app_meta_data->>'provider')
  INTO target_id, found_provider
  FROM auth.users
  WHERE LOWER(email) = LOWER(TRIM(lookup_email))
  LIMIT 1;

  IF target_id IS NULL THEN
    -- Fallback: check public.users
    SELECT id INTO target_id
    FROM public.users
    WHERE LOWER(email) = LOWER(TRIM(lookup_email))
    LIMIT 1;

    IF target_id IS NULL THEN
      RETURN NULL;
    END IF;
  END IF;

  -- 2. Check the earliest identity record in auth.identities
  SELECT provider INTO first_provider
  FROM auth.identities
  WHERE user_id = target_id
  ORDER BY created_at ASC
  LIMIT 1;

  IF first_provider IS NOT NULL AND first_provider <> '' THEN
    found_provider := first_provider;
  END IF;

  -- Normalize provider names
  IF found_provider = 'email' OR found_provider = 'password' THEN
    RETURN 'email';
  ELSIF found_provider ILIKE '%google%' THEN
    RETURN 'google';
  ELSIF found_provider ILIKE '%apple%' THEN
    RETURN 'apple';
  END IF;

  RETURN COALESCE(found_provider, 'email');
END;
$$;

REVOKE ALL ON FUNCTION public.get_auth_provider_for_email(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_auth_provider_for_email(TEXT) TO anon, authenticated;

-- ==============================================================================
-- Admin Verification Helper (Matches App Super-Admin & DB is_admin Flag)
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.is_admin_user()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.users u
    WHERE u.id = (select auth.uid()) AND u.is_admin = TRUE
  ) OR EXISTS (
    SELECT 1 FROM auth.users au
    WHERE au.id = (select auth.uid())
      AND au.email_confirmed_at IS NOT NULL
      AND LOWER(au.email) = 'manasnautiyal2@gmail.com'
  );
$$;

REVOKE ALL ON FUNCTION public.is_admin_user() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_admin_user() TO authenticated;

-- ==============================================================================
-- Atomic Connection Request Acceptance RPC
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.accept_connection_request(p_request_id UUID)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  req RECORD;
  v_u1 UUID;
  v_u2 UUID;
  v_match_id UUID;
  v_intro TEXT;
BEGIN
  SELECT * INTO req 
  FROM public.connection_requests 
  WHERE id = p_request_id AND receiver_id = (select auth.uid());

  IF req IS NULL THEN
    RAISE EXCEPTION 'Connection request not found or unauthorized.';
  END IF;

  IF req.sender_id < req.receiver_id THEN
    v_u1 := req.sender_id;
    v_u2 := req.receiver_id;
  ELSE
    v_u1 := req.receiver_id;
    v_u2 := req.sender_id;
  END IF;

  v_intro := COALESCE(NULLIF(TRIM(req.intro_message), ''), 'Connected!');

  SELECT id INTO v_match_id
  FROM public.matches
  WHERE (user1_id = v_u1 AND user2_id = v_u2)
     OR (user1_id = v_u2 AND user2_id = v_u1)
  LIMIT 1;

  IF v_match_id IS NULL THEN
    INSERT INTO public.matches (user1_id, user2_id, last_message, created_at)
    VALUES (
      v_u1,
      v_u2,
      jsonb_build_object(
        'text', v_intro,
        'sender_id', req.sender_id,
        'created_at', NOW(),
        'is_read', false,
        'type', 'text'
      ),
      NOW()
    )
    ON CONFLICT (user1_id, user2_id) DO UPDATE SET
      last_message = EXCLUDED.last_message
    RETURNING id INTO v_match_id;
  ELSE
    UPDATE public.matches
    SET last_message = jsonb_build_object(
      'text', v_intro,
      'sender_id', req.sender_id,
      'created_at', NOW(),
      'is_read', false,
      'type', 'text'
    )
    WHERE id = v_match_id;
  END IF;

  INSERT INTO public.messages (match_id, sender_id, text, type, is_read, created_at)
  VALUES (
    v_match_id,
    req.sender_id,
    v_intro,
    'text',
    false,
    NOW()
  );

  DELETE FROM public.connection_requests WHERE id = p_request_id;

  RETURN v_match_id;
END;
$$;

REVOKE ALL ON FUNCTION public.accept_connection_request(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_connection_request(UUID) TO authenticated;

-- ==============================================================================
-- Sensitive Columns Security Trigger
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.protect_user_sensitive_columns()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  caller_is_admin BOOLEAN;
BEGIN
  IF (select auth.uid()) IS NULL THEN
    RETURN NEW;
  END IF;

  caller_is_admin := public.is_admin_user();

  IF caller_is_admin IS NOT TRUE THEN
    IF NEW.is_admin IS DISTINCT FROM OLD.is_admin THEN
      RAISE EXCEPTION 'Unauthorized: Non-admin users cannot alter is_admin status.';
    END IF;

    IF NEW.is_email_verified IS DISTINCT FROM OLD.is_email_verified THEN
      RAISE EXCEPTION 'Unauthorized: Non-admin users cannot alter is_email_verified directly.';
    END IF;

    IF NEW.is_banned IS DISTINCT FROM OLD.is_banned THEN
      RAISE EXCEPTION 'Unauthorized: Non-admin users cannot alter ban status.';
    END IF;

    IF OLD.is_deleted IS TRUE AND NEW.is_deleted IS DISTINCT FROM OLD.is_deleted THEN
      RAISE EXCEPTION 'Unauthorized: Non-admin users cannot reactivate a deleted or banned account.';
    END IF;

    IF NEW.likes_count IS DISTINCT FROM OLD.likes_count THEN
      IF NOT (
        pg_trigger_depth() > 1
        AND current_setting('app.bypass_sensitive_check', true) = 'true'
      ) THEN
        RAISE EXCEPTION 'Unauthorized: likes_count is managed automatically by the server.';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_user_sensitive_columns ON public.users;
CREATE TRIGGER trg_protect_user_sensitive_columns
  BEFORE UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.protect_user_sensitive_columns();

REVOKE ALL ON FUNCTION public.protect_user_sensitive_columns() FROM PUBLIC, anon, authenticated;

-- ==============================================================================
-- Automatic Likes Count Synchronization Trigger
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.sync_likes_count()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  PERFORM set_config('app.bypass_sensitive_check', 'true', true);
  IF TG_OP = 'INSERT' THEN
    UPDATE public.users SET likes_count = COALESCE(likes_count, 0) + 1 WHERE id = NEW.receiver_id;
    PERFORM set_config('app.bypass_sensitive_check', '', true);
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    UPDATE public.users SET likes_count = GREATEST(0, COALESCE(likes_count, 0) - 1) WHERE id = OLD.receiver_id;
    PERFORM set_config('app.bypass_sensitive_check', '', true);
    RETURN OLD;
  END IF;
  PERFORM set_config('app.bypass_sensitive_check', '', true);
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_likes_count ON public.likes;
CREATE TRIGGER trg_sync_likes_count
  AFTER INSERT OR DELETE ON public.likes
  FOR EACH ROW EXECUTE FUNCTION public.sync_likes_count();

REVOKE ALL ON FUNCTION public.sync_likes_count() FROM PUBLIC, anon, authenticated;

-- ==============================================================================
-- Auto-Delete Proximity Rooms When Creator Moves Out of Range
-- ==============================================================================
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

  -- Matches the 150m coordinate-fuzzing / GPS-jitter buffer used by
  -- get_nearby_proximity_rooms and LocalRoomScreen.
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

DROP TRIGGER IF EXISTS trg_delete_out_of_range_creator_rooms ON public.users;
CREATE TRIGGER trg_delete_out_of_range_creator_rooms
  AFTER UPDATE OF location ON public.users
  FOR EACH ROW
  WHEN (NEW.location IS NOT NULL AND NEW.location IS DISTINCT FROM OLD.location)
  EXECUTE FUNCTION public.delete_out_of_range_creator_rooms();

REVOKE ALL ON FUNCTION public.delete_out_of_range_creator_rooms() FROM PUBLIC, anon, authenticated;

-- ==============================================================================
-- Message Integrity Triggers (Prevent Editing Others' Text & Allow Reactions)
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.protect_message_immutable_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  IF (select auth.uid()) IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.match_id IS DISTINCT FROM OLD.match_id
     OR NEW.sender_id IS DISTINCT FROM OLD.sender_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Immutable message fields cannot be changed.';
  END IF;

  IF OLD.sender_id IS DISTINCT FROM (select auth.uid()) THEN
    IF NEW.text IS DISTINCT FROM OLD.text
       OR NEW.type IS DISTINCT FROM OLD.type
       OR NEW.media_url IS DISTINCT FROM OLD.media_url
       OR NEW.duration_seconds IS DISTINCT FROM OLD.duration_seconds
       OR NEW.reply_to IS DISTINCT FROM OLD.reply_to
       OR NEW.is_deleted IS DISTINCT FROM OLD.is_deleted THEN
      RAISE EXCEPTION 'Unauthorized: Only the sender can modify or delete message content.';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_message_immutable_fields ON public.messages;
CREATE TRIGGER trg_protect_message_immutable_fields
  BEFORE UPDATE ON public.messages
  FOR EACH ROW EXECUTE FUNCTION public.protect_message_immutable_fields();

REVOKE ALL ON FUNCTION public.protect_message_immutable_fields() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.protect_room_message_immutable_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  IF (select auth.uid()) IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.room_id IS DISTINCT FROM OLD.room_id
     OR NEW.sender_id IS DISTINCT FROM OLD.sender_id
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'Immutable room message fields cannot be changed.';
  END IF;

  IF OLD.sender_id IS DISTINCT FROM (select auth.uid()) THEN
    IF NEW.text IS DISTINCT FROM OLD.text
       OR NEW.type IS DISTINCT FROM OLD.type
       OR NEW.media_url IS DISTINCT FROM OLD.media_url
       OR NEW.duration_seconds IS DISTINCT FROM OLD.duration_seconds
       OR NEW.reply_to IS DISTINCT FROM OLD.reply_to
       OR NEW.is_deleted IS DISTINCT FROM OLD.is_deleted THEN
      RAISE EXCEPTION 'Unauthorized: Only the sender can modify or delete room message content.';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_room_message_immutable_fields ON public.proximity_room_messages;
CREATE TRIGGER trg_protect_room_message_immutable_fields
  BEFORE UPDATE ON public.proximity_room_messages
  FOR EACH ROW EXECUTE FUNCTION public.protect_room_message_immutable_fields();

REVOKE ALL ON FUNCTION public.protect_room_message_immutable_fields() FROM PUBLIC, anon, authenticated;

-- ==============================================================================
-- Automatic User Profile Creation on Auth Signup
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
  INSERT INTO public.users (id, email, name, profile_picture, is_profile_completed)
  VALUES (
    new.id,
    new.email,
    COALESCE(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', split_part(new.email, '@', 1)),
    COALESCE(new.raw_user_meta_data->>'avatar_url', new.raw_user_meta_data->>'picture', ''),
    FALSE
  )
  ON CONFLICT (id) DO UPDATE SET
    email = EXCLUDED.email,
    updated_at = NOW();
  RETURN new;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

-- ==============================================================================
-- Row Level Security (RLS) Policies (InitPlan Optimized & Duplicates Cleaned)
-- ==============================================================================
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.blocks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.likes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.connection_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.matches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.proximity_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.proximity_room_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;

-- 1. Users Table Policies
DROP POLICY IF EXISTS "Public profiles are viewable by authenticated users" ON public.users;
DROP POLICY IF EXISTS "Users viewable by authenticated users" ON public.users;
CREATE POLICY "Users viewable by authenticated users" ON public.users
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Users can insert their own profile" ON public.users;
CREATE POLICY "Users can insert their own profile" ON public.users
  FOR INSERT TO authenticated WITH CHECK (id = (select auth.uid()));

DROP POLICY IF EXISTS "Users can update their own profile" ON public.users;
DROP POLICY IF EXISTS "Users can update own profile" ON public.users;
CREATE POLICY "Users can update own profile" ON public.users
  FOR UPDATE TO authenticated 
  USING (id = (select auth.uid()) OR public.is_admin_user() = true);

DROP POLICY IF EXISTS "Admins or owners can delete profile" ON public.users;
CREATE POLICY "Admins or owners can delete profile" ON public.users
  FOR DELETE TO authenticated 
  USING (id = (select auth.uid()) OR public.is_admin_user() = true);

-- 2. Blocks Policies
DROP POLICY IF EXISTS "Users can view and manage blocks" ON public.blocks;
DROP POLICY IF EXISTS "Users can view blocks they are part of" ON public.blocks;
CREATE POLICY "Users can view blocks they are part of" ON public.blocks
  FOR SELECT TO authenticated 
  USING (blocker_id = (select auth.uid()) OR blocked_id = (select auth.uid()));

DROP POLICY IF EXISTS "Users can create blocks" ON public.blocks;
CREATE POLICY "Users can create blocks" ON public.blocks
  FOR INSERT TO authenticated 
  WITH CHECK (blocker_id = (select auth.uid()));

DROP POLICY IF EXISTS "Users can remove their blocks" ON public.blocks;
CREATE POLICY "Users can remove their blocks" ON public.blocks
  FOR DELETE TO authenticated 
  USING (blocker_id = (select auth.uid()));

-- 3. Likes Policies
DROP POLICY IF EXISTS "Users can manage their likes" ON public.likes;
DROP POLICY IF EXISTS "Users can view likes they sent or received" ON public.likes;
CREATE POLICY "Users can view likes they sent or received" ON public.likes
  FOR SELECT TO authenticated 
  USING (sender_id = (select auth.uid()) OR receiver_id = (select auth.uid()));

DROP POLICY IF EXISTS "Users can insert likes" ON public.likes;
CREATE POLICY "Users can insert likes" ON public.likes
  FOR INSERT TO authenticated 
  WITH CHECK (sender_id = (select auth.uid()));

DROP POLICY IF EXISTS "Users can delete likes" ON public.likes;
CREATE POLICY "Users can delete likes" ON public.likes
  FOR DELETE TO authenticated 
  USING (sender_id = (select auth.uid()));

-- 4. Connection Requests Policies
DROP POLICY IF EXISTS "Users can manage connection requests" ON public.connection_requests;
DROP POLICY IF EXISTS "Users can view requests they sent or received" ON public.connection_requests;
CREATE POLICY "Users can view requests they sent or received" ON public.connection_requests
  FOR SELECT TO authenticated 
  USING (sender_id = (select auth.uid()) OR receiver_id = (select auth.uid()));

DROP POLICY IF EXISTS "Users can insert connection requests" ON public.connection_requests;
CREATE POLICY "Users can insert connection requests" ON public.connection_requests
  FOR INSERT TO authenticated 
  WITH CHECK (sender_id = (select auth.uid()));

DROP POLICY IF EXISTS "Users can update connection requests" ON public.connection_requests;
CREATE POLICY "Users can update connection requests" ON public.connection_requests
  FOR UPDATE TO authenticated 
  USING (sender_id = (select auth.uid()) OR receiver_id = (select auth.uid()))
  WITH CHECK (
    receiver_id = (select auth.uid())
    OR (sender_id = (select auth.uid()) AND status = 'pending')
  );

DROP POLICY IF EXISTS "Users can delete connection requests" ON public.connection_requests;
CREATE POLICY "Users can delete connection requests" ON public.connection_requests
  FOR DELETE TO authenticated 
  USING (sender_id = (select auth.uid()) OR receiver_id = (select auth.uid()));

-- 5. Matches Policies
DROP POLICY IF EXISTS "Participants can manage matches" ON public.matches;
DROP POLICY IF EXISTS "Participants can view matches" ON public.matches;
DROP POLICY IF EXISTS "Participants can view their matches" ON public.matches;
CREATE POLICY "Participants can view their matches" ON public.matches
  FOR SELECT TO authenticated 
  USING (
    user1_id = (select auth.uid())
    OR user2_id = (select auth.uid())
    OR public.is_admin_user() = true
  );

DROP POLICY IF EXISTS "Participants can create matches" ON public.matches;
CREATE POLICY "Participants can create matches" ON public.matches
  FOR INSERT TO authenticated 
  WITH CHECK (
    (user1_id = (select auth.uid()) OR user2_id = (select auth.uid()))
    AND (
      EXISTS (
        SELECT 1 FROM public.likes l
        WHERE l.receiver_id = (select auth.uid())
          AND l.sender_id = CASE WHEN user1_id = (select auth.uid()) THEN user2_id ELSE user1_id END
      )
      OR EXISTS (
        SELECT 1 FROM public.connection_requests cr
        WHERE cr.receiver_id = (select auth.uid())
          AND cr.sender_id = CASE WHEN user1_id = (select auth.uid()) THEN user2_id ELSE user1_id END
      )
    )
  );

DROP POLICY IF EXISTS "Participants can update matches" ON public.matches;
CREATE POLICY "Participants can update matches" ON public.matches
  FOR UPDATE TO authenticated 
  USING (user1_id = (select auth.uid()) OR user2_id = (select auth.uid()));

DROP POLICY IF EXISTS "Participants can delete matches" ON public.matches;
CREATE POLICY "Participants can delete matches" ON public.matches
  FOR DELETE TO authenticated 
  USING (user1_id = (select auth.uid()) OR user2_id = (select auth.uid()));

-- 6. Messages Policies
DROP POLICY IF EXISTS "Participants can view messages" ON public.messages;
DROP POLICY IF EXISTS "Match participants can view messages" ON public.messages;
CREATE POLICY "Match participants can view messages" ON public.messages
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.matches m
    WHERE m.id = match_id AND (m.user1_id = (select auth.uid()) OR m.user2_id = (select auth.uid()))
  ));

DROP POLICY IF EXISTS "Participants can insert messages" ON public.messages;
DROP POLICY IF EXISTS "Match participants can insert messages" ON public.messages;
CREATE POLICY "Match participants can insert messages" ON public.messages
  FOR INSERT TO authenticated
  WITH CHECK (
    (
      sender_id = (select auth.uid())
      OR EXISTS (
        SELECT 1 FROM public.connection_requests cr
        WHERE cr.sender_id = public.messages.sender_id AND cr.receiver_id = (select auth.uid())
      )
    ) AND
    EXISTS (
      SELECT 1 FROM public.matches m
      WHERE m.id = match_id AND (m.user1_id = (select auth.uid()) OR m.user2_id = (select auth.uid()))
    )
  );

DROP POLICY IF EXISTS "Participants can update messages" ON public.messages;
DROP POLICY IF EXISTS "Match participants can update messages" ON public.messages;
CREATE POLICY "Match participants can update messages" ON public.messages
  FOR UPDATE TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.matches m
    WHERE m.id = match_id AND (m.user1_id = (select auth.uid()) OR m.user2_id = (select auth.uid()))
  ));

DROP POLICY IF EXISTS "Senders can delete messages" ON public.messages;
CREATE POLICY "Senders can delete messages" ON public.messages
  FOR DELETE TO authenticated 
  USING (sender_id = (select auth.uid()));

-- 7. Proximity Public Rooms Policies
DROP POLICY IF EXISTS "Creators manage proximity rooms" ON public.proximity_rooms;
DROP POLICY IF EXISTS "Public proximity rooms read" ON public.proximity_rooms;
DROP POLICY IF EXISTS "Anyone authenticated can view proximity rooms" ON public.proximity_rooms;
CREATE POLICY "Anyone authenticated can view proximity rooms" ON public.proximity_rooms
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Users can create proximity rooms" ON public.proximity_rooms;
CREATE POLICY "Users can create proximity rooms" ON public.proximity_rooms
  FOR INSERT TO authenticated 
  WITH CHECK (creator_id = (select auth.uid()));

DROP POLICY IF EXISTS "Creators or Admins can update proximity rooms" ON public.proximity_rooms;
CREATE POLICY "Creators or Admins can update proximity rooms" ON public.proximity_rooms
  FOR UPDATE TO authenticated 
  USING (creator_id = (select auth.uid()) OR public.is_admin_user() = true);

DROP POLICY IF EXISTS "Creators or Admins can delete proximity rooms" ON public.proximity_rooms;
CREATE POLICY "Creators or Admins can delete proximity rooms" ON public.proximity_rooms
  FOR DELETE TO authenticated 
  USING (creator_id = (select auth.uid()) OR public.is_admin_user() = true);

-- 8. Proximity Room Messages Policies
DROP POLICY IF EXISTS "Proximity room messages read" ON public.proximity_room_messages;
DROP POLICY IF EXISTS "Anyone authenticated can view room messages" ON public.proximity_room_messages;
CREATE POLICY "Anyone authenticated can view room messages" ON public.proximity_room_messages
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Proximity room messages insert" ON public.proximity_room_messages;
DROP POLICY IF EXISTS "Users can insert room messages" ON public.proximity_room_messages;
CREATE POLICY "Users can insert room messages" ON public.proximity_room_messages
  FOR INSERT TO authenticated 
  WITH CHECK (sender_id = (select auth.uid()));

-- Allow authenticated users to toggle reactions (content edits/deletes are restricted to sender by trigger)
DROP POLICY IF EXISTS "Anyone authenticated can update room messages" ON public.proximity_room_messages;
DROP POLICY IF EXISTS "Users can update own room messages" ON public.proximity_room_messages;
DROP POLICY IF EXISTS "Authenticated users can update room messages" ON public.proximity_room_messages;
CREATE POLICY "Authenticated users can update room messages" ON public.proximity_room_messages
  FOR UPDATE TO authenticated 
  USING ((select auth.uid()) IS NOT NULL)
  WITH CHECK ((select auth.uid()) IS NOT NULL);

DROP POLICY IF EXISTS "Users can delete own room messages" ON public.proximity_room_messages;
CREATE POLICY "Users can delete own room messages" ON public.proximity_room_messages
  FOR DELETE TO authenticated 
  USING (sender_id = (select auth.uid()));

-- 9. Reports Policies
DROP POLICY IF EXISTS "Admins can view and update reports" ON public.reports;
DROP POLICY IF EXISTS "Admins can view reports" ON public.reports;
CREATE POLICY "Admins can view reports" ON public.reports
  FOR SELECT TO authenticated 
  USING (public.is_admin_user() = true);

DROP POLICY IF EXISTS "Users can insert reports" ON public.reports;
DROP POLICY IF EXISTS "Users can file reports" ON public.reports;
CREATE POLICY "Users can file reports" ON public.reports
  FOR INSERT TO authenticated 
  WITH CHECK (reporter_id = (select auth.uid()));

DROP POLICY IF EXISTS "Admins can update reports" ON public.reports;
CREATE POLICY "Admins can update reports" ON public.reports
  FOR UPDATE TO authenticated 
  USING (public.is_admin_user() = true);

DROP POLICY IF EXISTS "Admins can delete reports" ON public.reports;
CREATE POLICY "Admins can delete reports" ON public.reports
  FOR DELETE TO authenticated 
  USING (public.is_admin_user() = true);

-- ==============================================================================
-- Supabase Realtime Channels Publication (Idempotent - safe to re-run)
-- Note: Only tables subscribed with non-PK Realtime DELETE filters use FULL.
-- `users` uses PostGIS polling (not Realtime), `proximity_rooms` filters by PK `id`,
-- and `reports` uses an unfiltered admin stream.
-- ==============================================================================
ALTER TABLE public.users REPLICA IDENTITY DEFAULT;
ALTER TABLE public.blocks REPLICA IDENTITY FULL;
ALTER TABLE public.likes REPLICA IDENTITY FULL;
ALTER TABLE public.connection_requests REPLICA IDENTITY FULL;
ALTER TABLE public.matches REPLICA IDENTITY FULL;
ALTER TABLE public.messages REPLICA IDENTITY FULL;
ALTER TABLE public.proximity_rooms REPLICA IDENTITY DEFAULT;
ALTER TABLE public.proximity_room_messages REPLICA IDENTITY FULL;
ALTER TABLE public.reports REPLICA IDENTITY DEFAULT;

DO $$
DECLARE
  t TEXT;
  tables TEXT[] := ARRAY[
    'blocks',
    'likes',
    'connection_requests',
    'matches',
    'messages',
    'proximity_rooms',
    'proximity_room_messages',
    'reports'
  ];
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'users'
  ) THEN
    ALTER PUBLICATION supabase_realtime DROP TABLE public.users;
  END IF;

  FOREACH t IN ARRAY tables LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables 
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = t
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
    END IF;
  END LOOP;
END $$;

-- ==============================================================================
-- Supabase Storage Setup (Legacy `avatars` Bucket Cleanup & Policies)
-- Note: All user media (PFPs, gallery posts, and chat images) are stored in
-- Cloudflare R2 (`aroundu-media`) for $0 egress; legacy `avatars` policies are
-- retained so existing PFPs can still be cleaned up on replacement/deletion.
-- ==============================================================================
INSERT INTO storage.buckets (id, name, public) 
VALUES ('avatars', 'avatars', true) 
ON CONFLICT (id) DO NOTHING;

-- Restrict storage listing/update/delete to object owner or user's own UID prefix
DROP POLICY IF EXISTS "Public avatar access" ON storage.objects;
DROP POLICY IF EXISTS "Users can list own avatars" ON storage.objects;
CREATE POLICY "Users can list own avatars" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (
      owner = (select auth.uid())
      OR name LIKE ('profiles/' || (select auth.uid())::text || '/%')
      OR name LIKE ('chats/' || (select auth.uid())::text || '/%')
      OR name LIKE ((select auth.uid())::text || '/%')
    )
  );

DROP POLICY IF EXISTS "Authenticated user avatar upload" ON storage.objects;
CREATE POLICY "Authenticated user avatar upload" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'avatars'
    AND (
      owner = (select auth.uid())
      OR name LIKE ('profiles/' || (select auth.uid())::text || '/%')
      OR name LIKE ((select auth.uid())::text || '/%')
    )
  );

DROP POLICY IF EXISTS "Users can update own avatar" ON storage.objects;
CREATE POLICY "Users can update own avatar" ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (
      owner = (select auth.uid())
      OR name LIKE ('profiles/' || (select auth.uid())::text || '/%')
      OR name LIKE ((select auth.uid())::text || '/%')
    )
  );

DROP POLICY IF EXISTS "Users can delete own avatar" ON storage.objects;
CREATE POLICY "Users can delete own avatar" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (
      owner = (select auth.uid())
      OR name LIKE ('profiles/' || (select auth.uid())::text || '/%')
      OR name LIKE ('chats/' || (select auth.uid())::text || '/%')
      OR name LIKE ((select auth.uid())::text || '/%')
    )
  );

-- ==============================================================================
-- Automated Profile & Data Cleanup Triggers on User Deletion
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.cleanup_deleted_user_data()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, storage, extensions
AS $$
DECLARE
  target_user_id UUID;
BEGIN
  target_user_id := OLD.id;

  -- 1. Remove all reports where user was reporter or reported
  DELETE FROM public.reports 
  WHERE reporter_id = target_user_id OR reported_user_id = target_user_id;

  -- 2. Remove all proximity room messages & proximity rooms created by the user
  DELETE FROM public.proximity_room_messages 
  WHERE sender_id = target_user_id;

  DELETE FROM public.proximity_rooms 
  WHERE creator_id = target_user_id;

  -- 3. Remove all direct messages sent by the user
  DELETE FROM public.messages 
  WHERE sender_id = target_user_id;

  -- 4. Remove all matches involving the user (cascades remaining messages in those matches)
  DELETE FROM public.matches 
  WHERE user1_id = target_user_id OR user2_id = target_user_id;

  -- 5. Remove all connection requests sent or received by the user
  DELETE FROM public.connection_requests 
  WHERE sender_id = target_user_id OR receiver_id = target_user_id;

  -- 6. Remove all likes sent or received by the user
  DELETE FROM public.likes 
  WHERE sender_id = target_user_id OR receiver_id = target_user_id;

  -- 7. Remove all blocks involving the user
  DELETE FROM public.blocks 
  WHERE blocker_id = target_user_id OR blocked_id = target_user_id;

  -- 8. If triggered from auth.users, also remove the public.users profile row
  IF TG_TABLE_SCHEMA = 'auth' AND TG_TABLE_NAME = 'users' THEN
    DELETE FROM public.users WHERE id = target_user_id;
  END IF;

  RETURN OLD;
END;
$$;

REVOKE ALL ON FUNCTION public.cleanup_deleted_user_data() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_cleanup_user_data ON public.users;
CREATE TRIGGER trg_cleanup_user_data
  BEFORE DELETE ON public.users
  FOR EACH ROW
  EXECUTE FUNCTION public.cleanup_deleted_user_data();

DROP TRIGGER IF EXISTS trg_cleanup_auth_user_data ON auth.users;
CREATE TRIGGER trg_cleanup_auth_user_data
  BEFORE DELETE ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.cleanup_deleted_user_data();

-- ==============================================================================
-- Batched Profile Lookup, Atomic Social/Chat RPCs & Ephemeral Data Cleanup
-- ==============================================================================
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
LANGUAGE sql
STABLE
SET search_path = public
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
    COALESCE(u.is_ghost_mode, FALSE) AS is_ghost_mode,
    COALESCE(u.is_deleted, FALSE) AS is_deleted,
    COALESCE(u.is_banned, FALSE) AS is_banned,
    COALESCE(u.is_profile_completed, FALSE) AS is_profile_completed,
    u.last_active
  FROM public.users u
  WHERE u.id = ANY(p_user_ids)
  LIMIT 200;
$$;

REVOKE ALL ON FUNCTION public.get_profiles_summary(UUID[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_profiles_summary(UUID[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.send_like_and_check_match(p_target_user_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_u1 UUID;
  v_u2 UUID;
  v_is_mutual BOOLEAN := FALSE;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF p_target_user_id IS NULL OR p_target_user_id = v_uid THEN
    RETURN FALSE;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = v_uid AND b.blocked_id = p_target_user_id)
       OR (b.blocker_id = p_target_user_id AND b.blocked_id = v_uid)
  ) THEN
    RETURN FALSE;
  END IF;

  INSERT INTO public.likes (sender_id, receiver_id, created_at)
  VALUES (v_uid, p_target_user_id, NOW())
  ON CONFLICT (sender_id, receiver_id) DO NOTHING;

  SELECT EXISTS (
    SELECT 1 FROM public.likes l
    WHERE l.sender_id = p_target_user_id
      AND l.receiver_id = v_uid
  ) INTO v_is_mutual;

  IF v_is_mutual THEN
    v_u1 := LEAST(v_uid, p_target_user_id);
    v_u2 := GREATEST(v_uid, p_target_user_id);

    INSERT INTO public.matches (user1_id, user2_id, created_at)
    VALUES (v_u1, v_u2, NOW())
    ON CONFLICT (user1_id, user2_id) DO NOTHING;
  END IF;

  RETURN v_is_mutual;
END;
$$;

REVOKE ALL ON FUNCTION public.send_like_and_check_match(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_like_and_check_match(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.send_connection_request_safe(
  p_target_user_id UUID,
  p_intro_message TEXT
)
RETURNS TABLE (
  action TEXT,
  match_id UUID
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_intro TEXT;
  v_reverse_id UUID;
  v_match_id UUID;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF p_target_user_id IS NULL OR p_target_user_id = v_uid THEN
    RAISE EXCEPTION 'Cannot send a connection request to yourself.';
  END IF;

  v_intro := LEFT(TRIM(COALESCE(p_intro_message, '')), 500);
  IF v_intro = '' THEN
    RAISE EXCEPTION 'Intro message cannot be empty.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.blocks b
    WHERE (b.blocker_id = v_uid AND b.blocked_id = p_target_user_id)
       OR (b.blocker_id = p_target_user_id AND b.blocked_id = v_uid)
  ) THEN
    RAISE EXCEPTION 'Cannot send connection request to this user.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.matches m
    WHERE (m.user1_id = v_uid AND m.user2_id = p_target_user_id)
       OR (m.user1_id = p_target_user_id AND m.user2_id = v_uid)
  ) THEN
    RAISE EXCEPTION 'You are already connected with this user.';
  END IF;

  SELECT cr.id INTO v_reverse_id
  FROM public.connection_requests cr
  WHERE cr.sender_id = p_target_user_id
    AND cr.receiver_id = v_uid
    AND cr.status = 'pending'
  LIMIT 1;

  IF v_reverse_id IS NOT NULL THEN
    v_match_id := public.accept_connection_request(v_reverse_id);
    RETURN QUERY SELECT 'matched'::TEXT, v_match_id;
    RETURN;
  END IF;

  INSERT INTO public.connection_requests (sender_id, receiver_id, intro_message, status, created_at)
  VALUES (v_uid, p_target_user_id, v_intro, 'pending', NOW())
  ON CONFLICT (sender_id, receiver_id) DO UPDATE SET
    intro_message = EXCLUDED.intro_message,
    status = 'pending',
    created_at = NOW();

  RETURN QUERY SELECT 'requested'::TEXT, NULL::UUID;
END;
$$;

REVOKE ALL ON FUNCTION public.send_connection_request_safe(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_connection_request_safe(UUID, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.send_direct_message(
  p_match_id UUID,
  p_text TEXT,
  p_type TEXT DEFAULT 'text',
  p_media_url TEXT DEFAULT NULL,
  p_duration_seconds INT DEFAULT NULL,
  p_reply_to JSONB DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_msg_id UUID;
  v_now TIMESTAMPTZ := NOW();
  v_text TEXT := LEFT(COALESCE(p_text, ''), 2000);
  v_type TEXT := COALESCE(NULLIF(TRIM(p_type), ''), 'text');
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.matches m
    WHERE m.id = p_match_id
      AND (m.user1_id = v_uid OR m.user2_id = v_uid)
  ) THEN
    RAISE EXCEPTION 'Unauthorized: Not a participant in this match.';
  END IF;

  INSERT INTO public.messages (
    match_id, sender_id, text, type, media_url, duration_seconds,
    reply_to, reactions, is_read, is_deleted, is_starred, created_at
  )
  VALUES (
    p_match_id, v_uid, v_text, v_type, p_media_url, p_duration_seconds,
    p_reply_to, '{}'::jsonb, FALSE, FALSE, FALSE, v_now
  )
  RETURNING id INTO v_msg_id;

  UPDATE public.matches
  SET last_message = jsonb_build_object(
    'text', v_text,
    'sender_id', v_uid,
    'created_at', v_now,
    'is_read', FALSE,
    'type', v_type
  )
  WHERE id = p_match_id;

  RETURN v_msg_id;
END;
$$;

REVOKE ALL ON FUNCTION public.send_direct_message(UUID, TEXT, TEXT, TEXT, INT, JSONB) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_direct_message(UUID, TEXT, TEXT, TEXT, INT, JSONB) TO authenticated;

CREATE OR REPLACE FUNCTION public.mark_match_messages_read(p_match_id UUID)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RETURN;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.matches m
    WHERE m.id = p_match_id
      AND (m.user1_id = v_uid OR m.user2_id = v_uid)
  ) THEN
    RETURN;
  END IF;

  UPDATE public.messages
  SET is_read = TRUE
  WHERE match_id = p_match_id
    AND sender_id <> v_uid
    AND is_read = FALSE;

  UPDATE public.matches
  SET last_message = jsonb_set(last_message, '{is_read}', 'true'::jsonb)
  WHERE id = p_match_id
    AND last_message IS NOT NULL
    AND (last_message->>'sender_id') IS DISTINCT FROM v_uid::text
    AND COALESCE((last_message->>'is_read')::boolean, FALSE) = FALSE;
END;
$$;

REVOKE ALL ON FUNCTION public.mark_match_messages_read(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_match_messages_read(UUID) TO authenticated;

CREATE OR REPLACE FUNCTION public.toggle_message_reaction(
  p_message_id UUID,
  p_emoji TEXT,
  p_is_room BOOLEAN DEFAULT FALSE
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
  v_uid UUID := (select auth.uid());
  v_uid_text TEXT;
BEGIN
  IF v_uid IS NULL OR p_message_id IS NULL OR COALESCE(TRIM(p_emoji), '') = '' THEN
    RETURN;
  END IF;
  v_uid_text := v_uid::text;

  IF p_is_room THEN
    UPDATE public.proximity_room_messages
    SET reactions = CASE
      WHEN COALESCE(reactions, '{}'::jsonb)->>v_uid_text = p_emoji
        THEN COALESCE(reactions, '{}'::jsonb) - v_uid_text
      ELSE jsonb_set(COALESCE(reactions, '{}'::jsonb), ARRAY[v_uid_text], to_jsonb(p_emoji), TRUE)
    END
    WHERE id = p_message_id;
  ELSE
    UPDATE public.messages msg
    SET reactions = CASE
      WHEN COALESCE(msg.reactions, '{}'::jsonb)->>v_uid_text = p_emoji
        THEN COALESCE(msg.reactions, '{}'::jsonb) - v_uid_text
      ELSE jsonb_set(COALESCE(msg.reactions, '{}'::jsonb), ARRAY[v_uid_text], to_jsonb(p_emoji), TRUE)
    END
    WHERE msg.id = p_message_id
      AND EXISTS (
        SELECT 1 FROM public.matches m
        WHERE m.id = msg.match_id
          AND (m.user1_id = v_uid OR m.user2_id = v_uid)
      );
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.toggle_message_reaction(UUID, TEXT, BOOLEAN) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.toggle_message_reaction(UUID, TEXT, BOOLEAN) TO authenticated;

CREATE OR REPLACE FUNCTION public.cleanup_stale_ephemeral_data()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  DELETE FROM public.proximity_rooms
  WHERE COALESCE(is_global, FALSE) = FALSE
    AND created_at < (NOW() - INTERVAL '48 hours');

  DELETE FROM public.connection_requests
  WHERE status <> 'pending'
    AND created_at < (NOW() - INTERVAL '30 days');
END;
$$;

REVOKE ALL ON FUNCTION public.cleanup_stale_ephemeral_data() FROM PUBLIC, anon, authenticated;
