-- =============================================================================
-- AroundU — Never auto-add the Google/OAuth profile picture
-- Run this ONCE in Supabase Dashboard -> SQL Editor -> New query -> Run.
-- It is idempotent: safe to run more than once.
--
-- Previously, `handle_new_user` copied the OAuth provider photo
-- (raw_user_meta_data avatar_url/picture, e.g. from Google sign-in) into
-- users.profile_picture when an account was created. That automatic
-- profile picture is removed: new accounts start with no profile picture
-- and the user must explicitly choose one (plus at least one photo) in
-- profile setup — see 20261216120000_mandatory_profile_photos.sql.
--
-- This migration also removes the OAuth-avatar allowance from
-- `is_valid_media_url`, so Google/Apple avatar URLs can no longer be
-- stored as profile/post media through the API either. The function's
-- p_allow_oauth_avatar parameter is kept (and ignored) only so existing
-- callers keep their signature.
-- =============================================================================

-- 1. Media validator: OAuth avatars are never valid AroundU media -------

CREATE OR REPLACE FUNCTION public.is_valid_media_url(
  p_url TEXT,
  p_allow_oauth_avatar BOOLEAN DEFAULT FALSE,
  p_expected_folder TEXT DEFAULT NULL,
  p_owner_id UUID DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_url TEXT := TRIM(COALESCE(p_url, ''));
  v_path TEXT;
BEGIN
  IF v_url = '' THEN
    RETURN TRUE;
  END IF;

  IF char_length(v_url) > 1024 OR v_url ~ '\s' OR position('..' in v_url) > 0 THEN
    RETURN FALSE;
  END IF;

  IF v_url ~* '^https://pub-3d6a6c8bdb6345febf47a6a91c927962\.r2\.dev/[^?#]+' THEN
    IF p_expected_folder IS NOT NULL AND p_owner_id IS NOT NULL THEN
      v_path := regexp_replace(v_url, '^https://[^/]+/', '');
      IF p_expected_folder = 'profile_or_post' THEN
        RETURN v_path LIKE ('profiles/' || p_owner_id::text || '/%')
            OR v_path LIKE ('posts/' || p_owner_id::text || '/%');
      END IF;
      RETURN v_path LIKE (p_expected_folder || '/' || p_owner_id::text || '/%');
    END IF;
    RETURN TRUE;
  END IF;

  IF v_url ~* '^https://lmbilqgougwqazkdsxaq\.supabase\.co/storage/v1/object/(public|sign)/avatars/[^?#]+' THEN
    IF p_expected_folder IS NOT NULL AND p_owner_id IS NOT NULL THEN
      v_path := regexp_replace(v_url, '^https://[^/]+/storage/v1/object/(public|sign)/avatars/', '');
      IF p_expected_folder = 'profile_or_post' THEN
        RETURN v_path LIKE ('profiles/' || p_owner_id::text || '/%')
            OR v_path LIKE ('posts/' || p_owner_id::text || '/%')
            OR v_path LIKE (p_owner_id::text || '/%');
      END IF;
      RETURN v_path LIKE (p_expected_folder || '/' || p_owner_id::text || '/%')
          OR v_path LIKE (p_owner_id::text || '/%');
    END IF;
    RETURN TRUE;
  END IF;

  -- p_allow_oauth_avatar is retained only for signature compatibility with
  -- existing callers and is ignored: OAuth provider photos (Google/Apple
  -- avatars) are never accepted as AroundU profile/post media.

  RETURN FALSE;
END;
$$;

REVOKE ALL ON FUNCTION public.is_valid_media_url(TEXT, BOOLEAN, TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_valid_media_url(TEXT, BOOLEAN, TEXT, UUID) TO authenticated;

-- 2. Signup trigger: no OAuth photo copied into profile_picture ------
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, private
AS $$
BEGIN
  -- NOTE: no profile_picture is copied here. An OAuth provider photo
  -- (Google/Apple avatar_url/picture) must never become the user's
  -- profile picture — users choose one explicitly in profile setup.
  INSERT INTO public.users (id, email, name, is_profile_completed, is_email_verified)
  VALUES (
    new.id,
    LOWER(new.email),
    COALESCE(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', split_part(new.email, '@', 1)),
    FALSE,
    (new.email_confirmed_at IS NOT NULL)
  )
  ON CONFLICT (id) DO UPDATE SET
    email = LOWER(EXCLUDED.email),
    is_email_verified = (new.email_confirmed_at IS NOT NULL),
    updated_at = NOW();

  PERFORM private.restore_retained_blocks_for_user(new.id, new.email);
  RETURN new;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
