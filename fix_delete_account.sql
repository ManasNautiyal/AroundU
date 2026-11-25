-- ==============================================================================
-- AroundU: Robust Atomic Account Deletion RPC
-- Run this script in your Supabase Dashboard -> SQL Editor -> New Query -> Run
-- ==============================================================================

-- Ensure is_deleted column exists on public.users
ALTER TABLE public.users 
  ADD COLUMN IF NOT EXISTS is_deleted BOOLEAN DEFAULT FALSE;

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

-- Grant execution permissions
REVOKE ALL ON FUNCTION public.delete_user_account() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_user_account() TO authenticated;
