-- Let a user see the profile name and photo of people they blocked in the
-- Blocked Users list. Profiles are still hidden when the other user blocked
-- the viewer.
-- Run this in Supabase Dashboard -> SQL Editor -> New query -> Run.
-- It is idempotent: safe to run more than once.

DROP FUNCTION IF EXISTS public.get_profiles_summary(UUID[]);
CREATE OR REPLACE FUNCTION public.get_profiles_summary(p_user_ids UUID[])
RETURNS TABLE (
  id UUID,
  name TEXT,
  age INT,
  bio TEXT,
  gender TEXT,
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
        -- Only hide profiles when the other user blocked the viewer.
        NOT EXISTS (
          SELECT 1 FROM public.blocks b
          WHERE b.blocker_id = u.id AND b.blocked_id = v_uid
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
