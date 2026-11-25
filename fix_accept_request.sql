-- ==============================================================================
-- AroundU: Fix Connection Request Acceptance & Message Creation
-- Run this script in Supabase Dashboard -> SQL Editor -> New Query -> Run
-- ==============================================================================

-- 1. Atomic RPC function to accept a connection request and start the chat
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
  -- Fetch connection request and verify current authenticated user is the receiver
  SELECT * INTO req 
  FROM public.connection_requests 
  WHERE id = p_request_id AND receiver_id = (select auth.uid());

  IF req IS NULL THEN
    RAISE EXCEPTION 'Connection request not found or unauthorized.';
  END IF;

  -- Enforce consistent ordered user pair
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
    -- Create or update Match record with last_message preview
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

  -- Insert the introductory message into the messages table
  INSERT INTO public.messages (match_id, sender_id, text, type, is_read, created_at)
  VALUES (
    v_match_id,
    req.sender_id,
    v_intro,
    'text',
    false,
    NOW()
  );

  -- Remove the connection request
  DELETE FROM public.connection_requests WHERE id = p_request_id;

  RETURN v_match_id;
END;
$$;

REVOKE ALL ON FUNCTION public.accept_connection_request(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_connection_request(UUID) TO authenticated;

-- 2. Update messages RLS policy so participants can also insert initial message on connection acceptance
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
