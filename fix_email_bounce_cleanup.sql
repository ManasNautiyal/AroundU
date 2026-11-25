-- ==============================================================================
-- AroundU: Inspect & Clean Up Bounced / Stale Unconfirmed Test Accounts
-- Run this in Supabase Dashboard -> SQL Editor -> New Query
-- ==============================================================================

-- 1. READ-ONLY INSPECTION: Review unconfirmed accounts that may have bounced emails.
SELECT
  id,
  email,
  created_at,
  confirmation_sent_at,
  last_sign_in_at
FROM auth.users
WHERE email_confirmed_at IS NULL
ORDER BY created_at DESC;

-- 2. SAFE CLEANUP: Delete unconfirmed accounts using known test, placeholder,
--    reserved, or disposable email domains (cascades cleanly via triggers).
DELETE FROM auth.users
WHERE email_confirmed_at IS NULL
  AND (
    LOWER(SPLIT_PART(email, '@', 2)) IN (
      'example.com', 'example.org', 'example.net', 'example.edu',
      'test.com', 'test.org', 'test.net', 'testing.com',
      'fake.com', 'fakeemail.com', 'dummy.com', 'noemail.com', 'nomail.com',
      'invalid.com', 'nonexistent.com', 'doesnotexist.com', 'sample.com',
      'localhost', 'localhost.localdomain',
      'mailinator.com', 'guerrillamail.com', 'tempmail.com', 'yopmail.com',
      '10minutemail.com', 'trashmail.com', 'getnada.com',
      'gmial.com', 'gmal.com', 'gmai.com', 'gamil.com', 'gnail.com',
      'gmail.co', 'gmail.con', 'gmail.cm',
      'yaho.com', 'hotmal.com', 'hotmial.com', 'outlok.com'
    )
    OR LOWER(email) LIKE '%.test'
    OR LOWER(email) LIKE '%.example'
    OR LOWER(email) LIKE '%.invalid'
    OR LOWER(email) LIKE '%.localhost'
    OR LOWER(email) LIKE '%.local'
  );

-- 3. OPTIONAL: Uncomment to remove ALL stale unconfirmed accounts older than 48 hours.
-- DELETE FROM auth.users
-- WHERE email_confirmed_at IS NULL
--   AND created_at < NOW() - INTERVAL '48 hours';
