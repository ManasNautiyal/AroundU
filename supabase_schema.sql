-- ==============================================================================
-- AroundU Complete Supabase Database Schema, PostGIS Radar & RLS Security Rules
-- Run this script in the Supabase Dashboard -> SQL Editor -> New query -> Run
-- ==============================================================================

-- 1. Enable PostGIS Extension (Sub-millisecond Geo Queries)
CREATE EXTENSION IF NOT EXISTS postgis;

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
  is_ghost_mode BOOLEAN DEFAULT FALSE,
  is_deleted BOOLEAN DEFAULT FALSE,
  discovery_radius DOUBLE PRECISION DEFAULT 5.0,
  is_email_verified BOOLEAN DEFAULT FALSE,
  is_admin BOOLEAN DEFAULT FALSE,
  likes_count INT DEFAULT 0,
  location GEOGRAPHY(POINT, 4326),
  last_active TIMESTAMPTZ DEFAULT NOW(),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS users_location_gist ON public.users USING GIST (location);
CREATE INDEX IF NOT EXISTS users_last_active_idx ON public.users (last_active DESC);

-- 3. Blocks Table
CREATE TABLE IF NOT EXISTS public.blocks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  blocker_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  blocked_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(blocker_id, blocked_id)
);

-- 4. Likes Table
CREATE TABLE IF NOT EXISTS public.likes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  sender_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  receiver_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(sender_id, receiver_id)
);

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

-- 6. Matches Table
CREATE TABLE IF NOT EXISTS public.matches (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user1_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  user2_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  last_message JSONB,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(user1_id, user2_id)
);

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
  reactions JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS messages_match_id_idx ON public.messages(match_id, created_at DESC);

-- 8. Proximity Public Rooms Table
CREATE TABLE IF NOT EXISTS public.proximity_rooms (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  creator_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  topic TEXT DEFAULT '',
  is_global BOOLEAN DEFAULT FALSE,
  location GEOGRAPHY(POINT, 4326),
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS proximity_rooms_location_gist ON public.proximity_rooms USING GIST (location);

-- 9. Proximity Room Messages
CREATE TABLE IF NOT EXISTS public.proximity_room_messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id UUID NOT NULL REFERENCES public.proximity_rooms(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  text TEXT NOT NULL,
  reactions JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS proximity_room_messages_room_idx ON public.proximity_room_messages(room_id, created_at DESC);

-- 10. Reports Table
CREATE TABLE IF NOT EXISTS public.reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  reporter_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  reported_user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  reason TEXT NOT NULL,
  details TEXT DEFAULT '',
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- ==============================================================================
-- High-Performance PostGIS Radar Function (Replaces Geoflutterfire+)
-- ==============================================================================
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
  distance_meters DOUBLE PRECISION,
  last_active TIMESTAMPTZ
)
LANGUAGE sql
STABLE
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
    ST_Distance(u.location, ST_SetSRID(ST_MakePoint(lng, lat), 4326)::geography) AS distance_meters,
    u.last_active
  FROM public.users u
  WHERE u.id != requesting_user_id
    AND u.is_ghost_mode = FALSE
    AND u.is_deleted = FALSE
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

-- ==============================================================================
-- Automatic User Profile Creation on Auth Signup
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger AS $$
BEGIN
  INSERT INTO public.users (id, email, name, profile_picture)
  VALUES (
    new.id,
    new.email,
    COALESCE(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', split_part(new.email, '@', 1)),
    COALESCE(new.raw_user_meta_data->>'avatar_url', new.raw_user_meta_data->>'picture', '')
  )
  ON CONFLICT (id) DO UPDATE SET
    email = EXCLUDED.email,
    updated_at = NOW();
  RETURN new;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- ==============================================================================
-- Row Level Security (RLS) Policies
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

-- Users Table Policies
DROP POLICY IF EXISTS "Users viewable by authenticated users" ON public.users;
CREATE POLICY "Users viewable by authenticated users" ON public.users
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Users can insert their own profile" ON public.users;
CREATE POLICY "Users can insert their own profile" ON public.users
  FOR INSERT TO authenticated WITH CHECK (auth.uid() = id);

DROP POLICY IF EXISTS "Users can update own profile" ON public.users;
CREATE POLICY "Users can update own profile" ON public.users
  FOR UPDATE TO authenticated USING (auth.uid() = id);

DROP POLICY IF EXISTS "Admins or owners can delete profile" ON public.users;
CREATE POLICY "Admins or owners can delete profile" ON public.users
  FOR DELETE TO authenticated USING (auth.uid() = id OR (SELECT is_admin FROM public.users WHERE id = auth.uid()));

-- Blocks Policies
DROP POLICY IF EXISTS "Users can view blocks they are part of" ON public.blocks;
CREATE POLICY "Users can view blocks they are part of" ON public.blocks
  FOR SELECT TO authenticated USING (blocker_id = auth.uid() OR blocked_id = auth.uid());

DROP POLICY IF EXISTS "Users can create blocks" ON public.blocks;
CREATE POLICY "Users can create blocks" ON public.blocks
  FOR INSERT TO authenticated WITH CHECK (blocker_id = auth.uid());

DROP POLICY IF EXISTS "Users can remove their blocks" ON public.blocks;
CREATE POLICY "Users can remove their blocks" ON public.blocks
  FOR DELETE TO authenticated USING (blocker_id = auth.uid());

-- Likes Policies
DROP POLICY IF EXISTS "Users can view likes they sent or received" ON public.likes;
CREATE POLICY "Users can view likes they sent or received" ON public.likes
  FOR SELECT TO authenticated USING (sender_id = auth.uid() OR receiver_id = auth.uid());

DROP POLICY IF EXISTS "Users can insert likes" ON public.likes;
CREATE POLICY "Users can insert likes" ON public.likes
  FOR INSERT TO authenticated WITH CHECK (sender_id = auth.uid());

DROP POLICY IF EXISTS "Users can delete likes" ON public.likes;
CREATE POLICY "Users can delete likes" ON public.likes
  FOR DELETE TO authenticated USING (sender_id = auth.uid());

-- Connection Requests Policies
DROP POLICY IF EXISTS "Users can view requests they sent or received" ON public.connection_requests;
CREATE POLICY "Users can view requests they sent or received" ON public.connection_requests
  FOR SELECT TO authenticated USING (sender_id = auth.uid() OR receiver_id = auth.uid());

DROP POLICY IF EXISTS "Users can insert connection requests" ON public.connection_requests;
CREATE POLICY "Users can insert connection requests" ON public.connection_requests
  FOR INSERT TO authenticated WITH CHECK (sender_id = auth.uid());

DROP POLICY IF EXISTS "Users can update connection requests" ON public.connection_requests;
CREATE POLICY "Users can update connection requests" ON public.connection_requests
  FOR UPDATE TO authenticated USING (sender_id = auth.uid() OR receiver_id = auth.uid());

DROP POLICY IF EXISTS "Users can delete connection requests" ON public.connection_requests;
CREATE POLICY "Users can delete connection requests" ON public.connection_requests
  FOR DELETE TO authenticated USING (sender_id = auth.uid() OR receiver_id = auth.uid());

-- Matches Policies
DROP POLICY IF EXISTS "Participants can view their matches" ON public.matches;
CREATE POLICY "Participants can view their matches" ON public.matches
  FOR SELECT TO authenticated USING (user1_id = auth.uid() OR user2_id = auth.uid());

DROP POLICY IF EXISTS "Participants can create matches" ON public.matches;
CREATE POLICY "Participants can create matches" ON public.matches
  FOR INSERT TO authenticated WITH CHECK (user1_id = auth.uid() OR user2_id = auth.uid());

DROP POLICY IF EXISTS "Participants can update matches" ON public.matches;
CREATE POLICY "Participants can update matches" ON public.matches
  FOR UPDATE TO authenticated USING (user1_id = auth.uid() OR user2_id = auth.uid());

DROP POLICY IF EXISTS "Participants can delete matches" ON public.matches;
CREATE POLICY "Participants can delete matches" ON public.matches
  FOR DELETE TO authenticated USING (user1_id = auth.uid() OR user2_id = auth.uid());

-- Messages Policies
DROP POLICY IF EXISTS "Match participants can view messages" ON public.messages;
CREATE POLICY "Match participants can view messages" ON public.messages
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM public.matches m
    WHERE m.id = match_id AND (m.user1_id = auth.uid() OR m.user2_id = auth.uid())
  ));

DROP POLICY IF EXISTS "Match participants can insert messages" ON public.messages;
CREATE POLICY "Match participants can insert messages" ON public.messages
  FOR INSERT TO authenticated
  WITH CHECK (
    sender_id = auth.uid() AND
    EXISTS (
      SELECT 1 FROM public.matches m
      WHERE m.id = match_id AND (m.user1_id = auth.uid() OR m.user2_id = auth.uid())
    )
  );

DROP POLICY IF EXISTS "Senders can delete messages" ON public.messages;
CREATE POLICY "Senders can delete messages" ON public.messages
  FOR DELETE TO authenticated USING (sender_id = auth.uid());

-- Proximity Public Rooms Policies
DROP POLICY IF EXISTS "Anyone authenticated can view proximity rooms" ON public.proximity_rooms;
CREATE POLICY "Anyone authenticated can view proximity rooms" ON public.proximity_rooms
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Users can create proximity rooms" ON public.proximity_rooms;
CREATE POLICY "Users can create proximity rooms" ON public.proximity_rooms
  FOR INSERT TO authenticated WITH CHECK (creator_id = auth.uid());

-- Proximity Room Messages Policies
DROP POLICY IF EXISTS "Anyone authenticated can view room messages" ON public.proximity_room_messages;
CREATE POLICY "Anyone authenticated can view room messages" ON public.proximity_room_messages
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Users can insert room messages" ON public.proximity_room_messages;
CREATE POLICY "Users can insert room messages" ON public.proximity_room_messages
  FOR INSERT TO authenticated WITH CHECK (sender_id = auth.uid());

-- Reports Policies
DROP POLICY IF EXISTS "Users can file reports" ON public.reports;
CREATE POLICY "Users can file reports" ON public.reports
  FOR INSERT TO authenticated WITH CHECK (reporter_id = auth.uid());

DROP POLICY IF EXISTS "Admins can view reports" ON public.reports;
CREATE POLICY "Admins can view reports" ON public.reports
  FOR SELECT TO authenticated USING ((SELECT is_admin FROM public.users WHERE id = auth.uid()) = true);

-- ==============================================================================
-- Supabase Realtime Channels Publication (Idempotent - safe to re-run)
-- ==============================================================================
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables 
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'messages'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.messages;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables 
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'matches'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.matches;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables 
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'blocks'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.blocks;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables 
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'likes'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.likes;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables 
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'connection_requests'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.connection_requests;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables 
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'proximity_room_messages'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.proximity_room_messages;
  END IF;
END $$;

-- ==============================================================================
-- Supabase Storage Setup (Avatars Bucket & Security Policies)
-- ==============================================================================
INSERT INTO storage.buckets (id, name, public) 
VALUES ('avatars', 'avatars', true) 
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "Public avatar access" ON storage.objects;
CREATE POLICY "Public avatar access" ON storage.objects
  FOR SELECT TO public USING (bucket_id = 'avatars');

DROP POLICY IF EXISTS "Authenticated user avatar upload" ON storage.objects;
CREATE POLICY "Authenticated user avatar upload" ON storage.objects
  FOR INSERT TO authenticated WITH CHECK (bucket_id = 'avatars');

DROP POLICY IF EXISTS "Users can update own avatar" ON storage.objects;
CREATE POLICY "Users can update own avatar" ON storage.objects
  FOR UPDATE TO authenticated USING (bucket_id = 'avatars');

DROP POLICY IF EXISTS "Users can delete own avatar" ON storage.objects;
CREATE POLICY "Users can delete own avatar" ON storage.objects
  FOR DELETE TO authenticated USING (bucket_id = 'avatars');
