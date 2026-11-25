-- ==============================================================================
-- AroundU: Automated Profile & Data Cleanup Triggers on User Deletion
-- Run this script in Supabase Dashboard -> SQL Editor -> New Query -> Run
-- ==============================================================================

-- Ensure is_deleted column exists on public.users
ALTER TABLE public.users 
  ADD COLUMN IF NOT EXISTS is_deleted BOOLEAN DEFAULT FALSE;

-- 1. Create the unified cleanup trigger function
CREATE OR REPLACE FUNCTION public.cleanup_deleted_user_data()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, extensions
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

-- Trigger functions should never be directly executable via public RPC
REVOKE ALL ON FUNCTION public.cleanup_deleted_user_data() FROM PUBLIC, anon, authenticated;

-- 2. Trigger on public.users (fires before a profile is deleted)
DROP TRIGGER IF EXISTS trg_cleanup_user_data ON public.users;
CREATE TRIGGER trg_cleanup_user_data
  BEFORE DELETE ON public.users
  FOR EACH ROW
  EXECUTE FUNCTION public.cleanup_deleted_user_data();

-- 3. Trigger on auth.users (fires before an auth account is deleted)
DROP TRIGGER IF EXISTS trg_cleanup_auth_user_data ON auth.users;
CREATE TRIGGER trg_cleanup_auth_user_data
  BEFORE DELETE ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.cleanup_deleted_user_data();
