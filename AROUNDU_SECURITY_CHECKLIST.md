# AroundU – Prioritized Security Remediation Checklist (`AROUNDU_SECURITY_CHECKLIST.md`)

**Assessment Date:** 2026-12-04  
**Goal:** Actionable, prioritized checklist mapped directly to findings (`SEC-01`..`SEC-15` and `SEC-S01`..`SEC-S06`). Apply database/Edge changes in staging first and verify with integration tests against a test Supabase project before production rollout.

---

## P0 — Immediate Security Fixes (High Exploitation Impact / Safety & Abuse Risks)

- [ ] **P0.1 Prevent Self-Delete + Re-Insert Block/Report Evasion (`SEC-01`)**
  - Restrict `public.users` `DELETE` RLS (`supabase_schema.sql:1644-1646`) to `private.is_admin_user() = true` only.
  - Update `delete_user_account()` (`supabase_schema.sql:671-728`) and `cleanup_deleted_user_data()` (`2037-2095`) so abuse moderation `reports` targeting the user (`reported_user_id`) are retained/anonymized (e.g., via nullable `reported_user_id` + preserved identity hash / report log) and cannot be erased on demand, and prevent instant block laundering via deleted-account tombstones.
- [ ] **P0.2 Fail-Closed Rate Limiting in `r2-presign` & Fix Batch Multiplier (`SEC-05`, `SEC-10`)**
  - In `supabase/functions/r2-presign/index.ts:526-542`, return HTTP `500`/`503` if `SUPABASE_SERVICE_ROLE_KEY` is missing **or** if `consume_user_rate_limit` returns *any* error (remove the `if (rateErr.code !== 'PGRST202')` bypass).
  - Update `upload_batch` (`730-787`) to pass/consume `items.length` hits instead of `1`.
  - Confirm `supabase_schema.sql` (`consume_user_rate_limit`) is actually deployed on live Postgres (not the stale `consume_rate_limit` from `fix_schema_and_security.sql`).
- [ ] **P0.3 Enforce Mutual Consent / Ownership Before Deleting Peer Chat Media (`SEC-04`)**
  - In `supabase/functions/r2-presign/index.ts:657-728` (`delete_match_media`), disallow deleting the *peer's* `chats/<peerUid>/...` R2 objects when `deletedOnly` is `false` unless both participants deleted (`user1_deleted_at` & `user2_deleted_at`), `peer` is deleted, or caller is admin; otherwise delete only keys owned by `callerUid` (`chats/${callerUid}/`).
- [ ] **P0.4 Verify & Lock Down Live Supabase Auth Settings (`SEC-07`, `SEC-09`)**
  - In Supabase Dashboard -> Authentication -> Providers: verify **Confirm email** is **ON**, **Automatic Identity Linking** behavior matches anti-hijacking policy, and **Leaked Password Protection** is **ON**.
  - Update `private.is_active_user()` (`supabase_schema.sql:288-301`) to require `auth.users.email_confirmed_at IS NOT NULL`.
  - Remove user-writable `userMetadata?['iss']` trust from `AuthRepository.hasOAuthProvider()` (`lib/features/auth/data/repositories/auth_repository.dart:342-345`).
  - Protect `NEW.email` in `protect_user_sensitive_columns()` (`973-1044`) and add an `AFTER UPDATE OF email, email_confirmed_at ON auth.users` sync trigger.

---

## P1 — High-Priority Privacy, RLS & Location Hardening

- [ ] **P1.1 Lock Down `get_profiles_summary`, `get_nearby_users`, & `get_nearby_proximity_rooms` (`SEC-02`)**
  - Restrict `get_profiles_summary(UUID[])` (`supabase_schema.sql:2101-2167`) so non-admin callers cannot query arbitrary UUIDs for `is_ghost_mode`, `is_banned`, `is_deleted`, or `last_active` without an active relationship/discovery eligibility; strip moderation & ghost flags from non-self rows.
  - Add server-side rate limiting & coordinate-sweep throttling to `get_nearby_users` and `get_nearby_proximity_rooms` (derive anchor from throttled server location or rate-limit jumps).
  - Hide or exclude rooms created by `is_ghost_mode = TRUE` users in `get_nearby_proximity_rooms`.
- [ ] **P1.2 Clear Location When Ghost Mode Is Enabled & Harden Room Range Checks (`SEC-03`)**
  - Add a `BEFORE UPDATE ON public.users` trigger rule: when `NEW.is_ghost_mode = TRUE`, force `NEW.location := NULL` (and reject non-null `location` writes while in Ghost Mode). Update `UserRepository.updateGhostMode` accordingly.
  - Enforce `u.is_ghost_mode = FALSE` inside `private.is_user_in_room_range` (`461-500`) for non-global/non-creator room access, and apply `is_user_in_room_range` to `proximity_room_messages` `UPDATE`/`DELETE` policies (`1871-1879`).
- [ ] **P1.3 Fix Blocker Disclosure, Rejected Request Resurrection, & Soft-Delete / Reaction RLS (`SEC-06`)**
  - Change `public.blocks` `SELECT` policy (`supabase_schema.sql:1651-1653`) to `blocker_id = (select auth.uid()) AND private.is_active_user()`. Remove `blocks` from `supabase_realtime` and update `BlockService.getBlockedUsersStream` (`lib/features/safety/data/repositories/block_service.dart:146,155-156`) to stop querying `blocked_id = currentUserId` (let server/RPC enforce peer blocks cleanly).
  - In `protect_connection_request_immutable_fields` (`1400-1430`), forbid updates when `OLD.status <> 'pending'` and disallow direct `NEW.status = 'accepted'` outside `accept_connection_request` GUC; block `send_connection_request_safe` (`2314-2319`) from overwriting a `rejected` row back to `pending`.
  - Add `created_at > user1_deleted_at / user2_deleted_at` filtering inside `messages` `SELECT` RLS (`1764-1772`).
  - Add block + soft-delete cutoff checks inside `toggle_message_reaction` (`2719-2731`) for DMs.
- [ ] **P1.4 Move Chat & Profile Media Off Unauthenticated Public `r2.dev` to Random Keys + Authenticated Access (`SEC-04`)**
  - Replace predictable epoch-ms object names (`${uid}_${slot}_$ts$ext` / `${ts}_image.jpg`) in `StorageService` with cryptographic UUIDv4 filenames (`Uuid().v4()`).
  - Migrate private `chats/` media to short-lived presigned `GET` URLs or a Cloudflare Worker token-gating proxy rather than public unauthenticated `r2.dev` URLs.

---

## P2 — Medium-Priority Application, Edge & Ops Hardening

- [ ] **P2.1 Pin Exact Media Hostnames on Client & Server (`SEC-08`)**
  - Update `public.is_valid_media_url` (`supabase_schema.sql:424,436`) and `isSafeNetworkMediaUrl` (`lib/core/utils/input_sanitizer.dart:90-104`) to require the exact configured R2 domain and exact Supabase project host, and fix `host.endsWith('appleid.apple.com')` to require a leading dot (or exact host match).
- [ ] **P2.2 Eliminate Pre-Auth OAuth Provider Enumeration & Lockout (`SEC-09`)**
  - Replace public `anon` access on `get_auth_provider_for_email` (`730-797`) with a Turnstile/CAPTCHA-protected & IP-rate-limited auth preflight endpoint, and standardize signup/signin/reset messages to avoid disclosing email existence or provider choice.
  - Ensure Web and fallback `signInWithOAuth` / subsequent Apple flows handle provider conflicts consistently with verified Supabase Identity settings.
- [ ] **P2.3 Reconcile SQL Migration Drift (`SEC-10`)**
  - Replace dual-path instructions in `DEPLOYMENT_GUIDE.md:11` (`fix_schema_and_security.sql` + `supabase_scalability_and_cost_optimization.sql`) with deterministic `supabase/migrations/` files matching hardened `supabase_schema.sql` (`private` schema, `consume_user_rate_limit`, `delete_chat_for_me`, advisory locks, `REPLICA IDENTITY DEFAULT` on message tables).
- [ ] **P2.4 Harden Message Fields & Schema Triggers (`SEC-11`)**
  - Lock down direct `UPDATE` on `messages` & `proximity_room_messages` (protect `is_starred` or move to per-user state, block silent rewriting of historical text/media or record `edited_at`, disallow un-deleting `is_deleted = true`).
  - Validate `reply_to JSONB` size/keys in `validate_direct_message_write` & `validate_room_message_write`, and cap each `users.interests[]` element length in `validate_user_write`.
- [ ] **P2.5 Harden Admin Moderation, Audit Reliability, CORS & Web CSP (`SEC-12`)**
  - In `supabase/functions/admin-moderation/index.ts`, ban in Supabase Auth before/atomically with `public.users` (with rollback on error), verify `admin_audit_logs` inserts succeed, and sync verified flag cleanly.
  - Remove legacy direct-table fallback in `AdminRepository` once Edge Function deployment is confirmed; route `deleteProximityRoom` through an audited Edge Function that cleans up R2 room media.
  - Configure `ALLOWED_ORIGINS` on both Edge Functions, restrict `cors.json` `AllowedOrigins` from `["*"]` to the production Web origin before web launch, and remove `'unsafe-eval'`, `http://localhost:*`, `ws://*`, and wildcard hosts from `web/index.html` production CSP.
- [ ] **P2.6 Secret Hygiene, Key Rotation & Git History Cleanup (`SEC-13`, `SEC-S01`..`SEC-S05`)**
  - Remove plaintext `functions/.env` after verifying R2 secrets are set via `supabase secrets set` (and rotate R2 keys if `functions/.env` was ever backed up/synced externally).
  - Store `android/key.properties` & `upload-keystore.jks` outside the repo directory (e.g., encrypted vault / CI secret variables) and confirm Google Play App Signing is active.
  - Clean historical Firebase config files from Git history (`git filter-repo`) before any public repo exposure; verify legacy `aroundu-f57a3` Cloud Functions and GCP API keys are restricted/disabled.

---

## P3 — Low-Priority Hardening, Mobile Storage & Dependency Maintenance

- [ ] **P3.1 Private Realtime Channels & Hardware-Backed Token Storage (`SEC-14`)**
  - Upgrade `'typing:$matchId'` in `ChatRepository` (`271-326`) to Supabase Private Broadcast channels with Realtime RLS authorization checks.
  - Configure a custom `LocalStorage` adapter using `flutter_secure_storage` (iOS Keychain / Android EncryptedSharedPreferences) in `SupabaseConfig.initialize()`.
- [ ] **P3.2 Account Deletion Ordering, Re-Auth, & Error Hygiene (`SEC-14`)**
  - Move `deleteUserStorageData()` *after* `deleteCurrentUser()` (or invoke R2 purge server-side after Auth/DB confirmation) so failed deletion attempts do not wipe a user's photos prematurely.
  - Require fresh `reauthenticateWithGoogle()` / Apple re-auth (not merely typing `"DELETE"`) in `settings_screen.dart:1183-1205` for OAuth accounts.
  - Sanitize raw `$e` / `PostgrestException.message` strings in `ConnectionIntroSheet`, `ProfileSetupScreen`, and `AuthRepository` before showing UI errors; surface `BlockService.blockUser` failures properly instead of swallowing errors.
  - Host `assetlinks.json` & `apple-app-site-association` and switch `AUTH_REDIRECT_URL` from custom scheme `aroundu://login-callback` to verified HTTPS App/Universal Links when domain launches.
- [ ] **P3.3 Dependency & Permission Lifecycle Updates (`SEC-15`)**
  - Update outdated direct packages (`geolocator`, `flutter_local_notifications`, `google_sign_in`, `cached_network_image`, `flutter_riverpod`, `intl`), drop discontinued dev dependencies if migrating generators, and re-verify `ACCESS_BACKGROUND_LOCATION` necessity.
  - Enable `pg_cron` (`cleanup_stale_ephemeral_data`), deploy external cron for `cleanup_expired_room_media` with `CRON_SECRET`, apply `r2-lifecycle.json` on Cloudflare R2, and verify legacy Supabase `avatars` bucket is set to Private.
