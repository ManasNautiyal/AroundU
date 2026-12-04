# AroundU – Complete Security Audit & Vulnerability Assessment (`AROUNDU_SECURITY_AUDIT.md`)

**Assessment Date:** 2026-12-04  
**Auditor Mode:** Read-Only Application Security & Backend Audit (no source files, keys, or live services modified)  
**Target Stack:** Flutter (`3.44.2` / Dart `3.12.2`) for Android, iOS, and Web; Supabase (PostgreSQL + PostGIS, GoTrue Auth, PostgREST, Realtime, Edge Functions, Storage); Cloudflare R2 (`r2.dev`).

---

## 1. Executive Summary

AroundU already includes substantial baseline hardening (`SECURITY_AUDIT.md`, `supabase_schema.sql`): RLS is enabled across all tables, PostGIS sits in `extensions`, location fuzzing exists on SQL write triggers (`fuzz_geography_point`), admin checks verify `is_admin` / `app_metadata` in DB triggers and Edge Functions, R2 uploads enforce JWT + extension/MIME/10 MB caps via `r2-presign`, and Android backup/cleartext protections (`allowBackup="false"`, `cleartextTrafficPermitted="false"`, `isMinifyEnabled = true`) are configured.

However, deep code and schema inspection uncovered **15 actionable security findings** (**0 Critical, 7 High, 6 Medium, 2 Low**) plus **5 unverified live-infrastructure dependencies**. Notably, a client interacting directly with Supabase PostgREST, RPC, and Edge Functions (using the public URL and `sb_p...****` publishable key extracted from the Web/APK build) can still:
- Erase moderation reports and all blocks placed against them by deleting/re-inserting their `public.users` row (`SEC-01`).
- Scrape global user profiles and 150m grid locations, monitor Ghost Mode toggles and `last_active` timestamps of known UUIDs via `get_profiles_summary`, and spoof GPS coordinates to join geofenced proximity rooms anywhere (`SEC-02`, `SEC-03`).
- Unilaterally destroy a chat partner's uploaded R2 chat media via `delete_match_media`, and potentially exhaust R2 storage/bandwidth where `r2-presign` rate limiting fails open (`PGRST202` / schema drift / 10× batch multiplier) (`SEC-04`, `SEC-05`).
- Learn in real time who blocked them (`blocks` SELECT + Realtime), resurrect rejected connection requests indefinitely, and bypass email-verification gates (`SEC-06`, `SEC-07`).

### Severity Breakdown (Confirmed vs Suspected)

| Severity | Count | Finding IDs |
|---|---|---|
| **CRITICAL** | 0 | — *(Note: `SEC-05` / `SEC-07` can escalate if live Supabase `Confirm Email` is off or `fix_schema_and_security.sql` was deployed without `supabase_schema.sql` — marked Unverified Live Config)* |
| **HIGH** | 7 | `SEC-01`, `SEC-02`, `SEC-03`, `SEC-04`, `SEC-05`, `SEC-06`, `SEC-07` |
| **MEDIUM** | 6 | `SEC-08`, `SEC-09`, `SEC-10`, `SEC-11`, `SEC-12`, `SEC-13` |
| **LOW** | 2 | `SEC-14`, `SEC-15` |

---

## 2. Application Attack Surface & Entry Points (Phase 1)

1. **Supabase Auth (`/auth/v1/*`):** Email/password signup/signin/reset, PKCE OAuth (`aroundu://login-callback` on mobile, origin redirect on Web), native Google & Apple ID token sign-in.
2. **Supabase PostgREST (`/rest/v1/*`):** Direct CRUD against `users`, `blocks`, `likes`, `connection_requests`, `matches`, `messages`, `proximity_rooms`, `proximity_room_messages`, `reports`, `admin_audit_logs`. Authenticated via client-extracted publishable key (`sb_p...****`) + user JWT.
3. **Supabase PostgreSQL RPCs (`/rest/v1/rpc/*`):** Anonymous `get_auth_provider_for_email`; authenticated discovery (`get_nearby_users`, `get_nearby_proximity_rooms`, `get_profiles_summary`), social/chat RPCs (`send_like_and_check_match`, `send_connection_request_safe`, `accept_connection_request`, `send_direct_message`, `mark_match_messages_read`, `delete_chat_for_me`, `purge_deleted_chat_data`, `toggle_message_reaction`, `block_user_safe`, `delete_user_account`, `is_admin_user`, `is_valid_media_url`).
4. **Supabase Edge Functions (`verify_jwt = false` in `supabase/config.toml`):** `r2-presign` (`upload`, `upload_batch`, `delete`, `delete_user_media`, `delete_room_media`, `delete_match_media`, `cleanup_expired_room_media`) and `admin-moderation` (`set_ban_status`, `set_verification_status`, `update_report_status`).
5. **Supabase Realtime (`/realtime/v1/*`):** `postgres_changes` on `blocks`, `likes`, `connection_requests`, `matches`, `messages`, `proximity_rooms`, `proximity_room_messages`; Broadcast channels `'typing:<matchId>'`.
6. **Cloudflare R2 (`pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev`):** Presigned `PUT` uploads and unauthenticated public `GET`/`HEAD` downloads; CORS policy (`cors.json`).
7. **Mobile & Web Clients (`com.aroundu.aroundu`):** Android `MainActivity` (`exported=true`, `aroundu://login-callback`), iOS `Info.plist` URL scheme `aroundu` + Apple Sign-In entitlement, Web CSP (`web/index.html`) + localStorage token persistence.

---

## 3. Detailed Security Findings (Phases 2–7)

### [SEC-01] Block & Moderation Report Evasion via `public.users` Self-Deletion and Re-Creation
- **Severity:** **HIGH** | **Confidence:** **Confirmed (Static SQL Audit)**
- **Affected Locations:**
  - `supabase_schema.sql:1632-1634` (`Users can insert their own profile`)
  - `supabase_schema.sql:1644-1646` (`Admins or owners can delete profile`)
  - `supabase_schema.sql:2037-2095` (`cleanup_deleted_user_data`, `trg_cleanup_user_data`)
  - `supabase_schema.sql:671-728` (`delete_user_account`)
- **Description:** Row-level security grants active users `DELETE` permission directly on `public.users` (`id = auth.uid()`). Its `BEFORE DELETE` trigger (`cleanup_deleted_user_data`) deletes all `reports` where `reported_user_id = OLD.id` (`2048-2049`) and all `blocks` where `blocked_id = OLD.id` (`2069-2070`), without deleting the underlying `auth.users` account. Meanwhile, `"Users can insert their own profile"` allows any authenticated user to re-insert a `public.users` row with `id = auth.uid()`. Similarly, `delete_user_account()` wipes incoming `reports` and `blocks` for non-banned users before deleting `auth.users`.
- **Theoretical Attack Scenario:** A harassing user who has been blocked by multiple victims and reported by them (before an admin acts) calls the Supabase REST API directly to delete their `public.users` row and immediately inserts a new `public.users` row using the same active JWT. All blocks and moderation reports targeting their account vanish, allowing them to rediscover and message victims who blocked them.
- **Preconditions:** Valid non-banned user JWT.
- **Potential Impact:** Complete bypass of user safety blocks and deletion of moderation audit evidence before admin review.
- **Recommended Fix:**
  1. Change `"Admins or owners can delete profile"` on `public.users` to `USING (private.is_admin_user() = true)` so clients cannot delete `public.users` directly without `delete_user_account()`.
  2. Never delete incoming moderation `reports` (`reported_user_id`) on user self-delete — anonymize or detach FK (`ON DELETE SET NULL` on a preserved report snapshot/hash) and preserve safety blocks/tombstones across re-registrations where abuse is indicated.

---

### [SEC-02] Global User/Coordinate Scraping & Ghost-Mode State Surveillance
- **Severity:** **HIGH** | **Confidence:** **Confirmed (Static SQL Audit)**
- **Affected Locations:**
  - `supabase_schema.sql:509-586` (`get_nearby_users`)
  - `supabase_schema.sql:592-666` (`get_nearby_proximity_rooms`)
  - `supabase_schema.sql:357-395` (`fuzz_geography_point`)
  - `supabase_schema.sql:2101-2170` (`get_profiles_summary`)
- **Description:**
  1. `get_nearby_users` accepts caller-controlled `(lat, lng)` up to a `10.0 km` radius (`537`), applies no rate limiting or call-frequency throttling, and returns up to `100` user profiles alongside quantized `lat_val`, `lng_val`, `distance_meters`, and `last_active` (`548-563`). Because `fuzz_geography_point` (`366-386`) snaps points deterministically to ~150m grid nodes (`v_step = 0.00135`), grid sweeps scrape the entire discoverable userbase and detect the exact moment a target crosses a grid boundary line (`(k + 0.5) * 0.00135`).
  2. `get_profiles_summary(UUID[])` (`2101-2167`) returns profile data plus `is_ghost_mode`, `is_deleted`, `is_banned`, `likes_count`, and `last_active` (`2148-2153`) for up to `500` arbitrary UUIDs per call without checking whether the caller is matched, in-range, or even visible. Any attacker holding historical UUIDs can continuously monitor when a victim enables/disables Ghost Mode or goes online (`last_active`).
  3. `get_nearby_proximity_rooms` (`592-666`) likewise accepts arbitrary `(lat, lng)` up to `10 km`, exposes `creator_id` and room coordinates (`625,630-631`), and does not filter out rooms created by users who later enabled `is_ghost_mode = TRUE` (`650-654`).
- **Theoretical Attack Scenario:** A scraper iterates synthetic `(lat, lng)` coordinates on a 10 km grid across a city to harvest profiles and ~150m coordinates, then polls `get_profiles_summary` with harvested UUIDs every minute to track targets' online activity (`last_active`) and Ghost Mode toggles even after targets turn Ghost Mode ON.
- **Preconditions:** Any single authenticated active account.
- **Potential Impact:** Mass profile harvesting, physical movement inference along 150m grid transitions, and bypass of Ghost Mode activity privacy.
- **Recommended Fix:**
  1. Add server-side rate limiting + query displacement throttling on `get_nearby_users` and `get_nearby_proximity_rooms` (or derive anchor coordinates from the caller's throttled server-stored `users.location` with per-account sweep limits).
  2. Restrict `get_profiles_summary(p_user_ids)` so it only returns rows where `u.id = v_uid`, admin, matched/pending request partner, or non-ghost/discoverable, and strip `is_ghost_mode`, `is_banned`, `is_deleted`, and exact `last_active` from non-admin non-self responses.
  3. Hide or exclude rooms created by `is_ghost_mode = TRUE` users in `get_nearby_proximity_rooms` (or scrub `creator_id` / require anonymous room attribution when creator is in Ghost Mode).
  4. Apply a per-user spatial salt or coarse H3/geohash bucketing rather than a globally static grid midpoint, and return rounded distance bands (`< 200m`, `< 500m`, etc.) instead of `lat_val`/`lng_val` + continuous `distance_meters` where UI allows.

---

### [SEC-03] GPS Spoofing Unlocks Geofenced Rooms Worldwide & Ghost Mode Retains Historical Coordinates
- **Severity:** **HIGH** | **Confidence:** **Confirmed (Static Code & SQL Audit)**
- **Affected Locations:**
  - `supabase_schema.sql:461-500` (`private.is_user_in_room_range`)
  - `supabase_schema.sql:1638-1641` (`Users can update own profile`)
  - `supabase_schema.sql:1821-1880` (`proximity_rooms` & `proximity_room_messages` RLS)
  - `lib/features/discovery/presentation/controllers/discovery_providers.dart:18-46`
  - `lib/features/discovery/data/repositories/user_repository.dart:408-413`
  - `lib/core/services/app_observers.dart:42-48`
- **Description:**
  1. Authenticated users can `PATCH /rest/v1/users` with arbitrary `location` coordinates. Both `private.is_user_in_room_range` (`488-497`) and `get_nearby_proximity_rooms` (`592`) rely on client-supplied coordinates. In addition, `proximity_room_messages` `UPDATE` (`1871-1874`) and `DELETE` (`1877-1879`) policies omit `private.is_user_in_room_range`.
  2. When Ghost Mode is enabled (`GhostModeController.setGhostMode` -> `UserRepository.updateGhostMode`), the client stops writing *new* updates (`app_observers.dart:45-48`) **without setting `users.location = NULL`**. The user's last ~150m coordinate remains persisted in Postgres `public.users`, and `private.is_user_in_room_range` (`488-497`) still passes while `is_ghost_mode = TRUE`.
- **Theoretical Attack Scenario:** A remote attacker updates `public.users.location` to any target city's downtown coordinates, calls `get_nearby_proximity_rooms`, and reads/posts messages in every geofenced local room worldwide. Conversely, a user turning on Ghost Mode expects their location to vanish, yet their last coordinates persist in Postgres.
- **Preconditions:** Authenticated active user (for room access); OS/API location spoofing is inherent to client GPS unless platform integrity attestation is added.
- **Potential Impact:** Bypass of proximity-room geofencing; retention of historical coordinates during Ghost Mode.
- **Recommended Fix:**
  1. On enabling `is_ghost_mode = TRUE`, enforce via DB trigger (`BEFORE UPDATE ON public.users`) that `NEW.location := NULL` (and keep `location = NULL` whenever `is_ghost_mode = TRUE`).
  2. Reject `is_user_in_room_range` when the caller has `is_ghost_mode = TRUE` for non-global, non-creator rooms, and enforce `is_user_in_room_range` on `proximity_room_messages` `UPDATE`/`DELETE`.
  3. Add velocity/teleport checks (`location_updated_at` vs distance jump) and optional Play Integrity / App Attest verification if strong physical presence guarantees are required.

---

### [SEC-04] Unilateral Destruction of Peer Chat Media (`delete_match_media`) & Unauthenticated Predictable R2 URLs
- **Severity:** **HIGH** | **Confidence:** **Confirmed (Static Edge Function & Flutter Audit)**
- **Affected Locations:**
  - `supabase/functions/r2-presign/index.ts:657-728` (`delete_match_media`), `297-316` (`collectChatKeysFromMessages`), `474-478,781,845`
  - `lib/core/services/storage_service.dart:122,248,253,273,414,939-968`
- **Description:**
  1. In `r2-presign/index.ts:657-728`, calling `action: 'delete_match_media'` with `deletedOnly` omitted or `false` verifies only that `callerUid` is a participant in `matchId` (`674`), then deletes R2 keys for **both** participants' messages (`706-725`) — including images uploaded by the other user. (`StorageService.deleteMatchR2MediaBetweenUsers` invokes this without `deletedOnly: true`.)
  2. All chat, profile, and post media reside on a public unauthenticated `r2.dev` bucket (`pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev`) using predictable millisecond-epoch filenames (`${uid}_${slot}_$ts$ext` / `${ts}_image.jpg`) rather than high-entropy UUIDv4 paths behind signed GET URLs.
- **Theoretical Attack Scenario:** Before blocking/reporting a victim or out of spite, a matched user invokes `delete_match_media` without `deletedOnly` to permanently purge all images the victim uploaded in that conversation (even while the victim's chat view remains active or as moderation evidence). Additionally, any leaked or brute-forced `chats/<uid>/<timestamp>_image.jpg` URL on `*.r2.dev` is readable without authentication.
- **Preconditions:** Match membership for `delete_match_media`; UID + approximate upload timestamp (or leaked URL) for public `r2.dev` media retrieval.
- **Potential Impact:** Unauthorized deletion of another user's R2 objects; public unauthenticated exposure of private chat photos if URLs/keys leak.
- **Recommended Fix:**
  1. Require `deletedOnly = true` (server-enforced mutual deletion or `is_deleted` peer check) before deleting the *peer's* R2 keys in `delete_match_media`, OR restrict non-mutual deletion strictly to `sender_id = callerUid` keys.
  2. Replace `r2.dev` public serving with a private R2 bucket behind short-lived presigned GET URLs or HMAC-signed Cloudflare Worker proxy, and generate random UUIDv4 object keys (`<folder>/<uid>/<uuid>.<ext>`) instead of predictable timestamps.

---

### [SEC-05] Fail-Open Upload Rate Limiting (`r2-presign`) & 10× Batch Amplification
- **Severity:** **HIGH** | **Confidence:** **Confirmed (Edge Function & SQL Audit)**
- **Affected Locations:**
  - `supabase/functions/r2-presign/index.ts:525-542`, `730-787`
  - `fix_schema_and_security.sql:174-222` (`consume_rate_limit`)
  - `DEPLOYMENT_GUIDE.md:11`
- **Description:**
  1. `r2-presign` only enforces rate limiting `if (serviceRoleKey)` (`526`) and explicitly skips errors when `rateErr.code === 'PGRST202'` (`535`).
  2. Existing deployments updated via `DEPLOYMENT_GUIDE.md:11` (`fix_schema_and_security.sql` + `supabase_scalability_and_cost_optimization.sql`) create `public.consume_rate_limit` rather than `public.consume_user_rate_limit` — causing `r2-presign` to hit `PGRST202` on every call and **fail open** with zero rate limiting.
  3. Even with `supabase_schema.sql` applied, `upload_batch` (`730-787`) charges only **1** rate-limit hit for up to `10` items × `10 MB`, allowing `300` presigned `PUT` URLs (`3.0 GB`) per 10-minute window per user without DB persistence tracking of unused uploads.
- **Theoretical Attack Scenario:** Any active user calls `upload_batch` repeatedly (especially if `PGRST202` is triggered on a drifted schema or missing `SUPABASE_SERVICE_ROLE_KEY`) to upload gigabytes of unreferenced files directly to R2 via valid presigned URLs, driving storage/egress costs.
- **Preconditions:** Valid authenticated non-banned user JWT.
- **Potential Impact:** R2 storage exhaustion / billing abuse and orphaned media buildup.
- **Recommended Fix:**
  1. Fail **closed** (`500`/`503`) in `r2-presign` whenever `serviceRoleKey` is empty OR `consume_user_rate_limit` returns any error (including `PGRST202`).
  2. Charge `p_hits = items.length` in `consume_user_rate_limit` for `upload_batch`.
  3. Schedule periodic R2 orphan reconciliation or apply bucket lifecycle tagging for unreferenced keys.

---

### [SEC-06] Block Privacy Leakage, Connection-Request Harassment Resurrection, & Post-Block / Soft-Delete Bypass
- **Severity:** **HIGH** | **Confidence:** **Confirmed (Static SQL & Flutter Audit)**
- **Affected Locations:**
  - `supabase_schema.sql:1651-1653,1923,1939` (`blocks` SELECT & Realtime) & `lib/features/safety/data/repositories/block_service.dart:146,155-156`
  - `supabase_schema.sql:1400-1430,1718-1726,2314-2319` (`connection_requests`)
  - `supabase_schema.sql:1764-1772` (`messages` SELECT) & `2719-2731` (`toggle_message_reaction`)
  - `supabase_schema.sql:1757-1759` (`matches` DELETE)
- **Description:** Four relational access-control weaknesses undermine blocking, rejection, and chat deletion semantics:
  1. **Blocker disclosure:** `blocks` RLS `SELECT` (`1651-1653`) allows `blocked_id = auth.uid()` and publishes `blocks` to `supabase_realtime` (`REPLICA IDENTITY FULL`), notifying blocked users in real time of who blocked them (actually consumed by `BlockService.getBlockedUsersStream` on line `146`/`156`!).
  2. **Rejected request resurrection:** `connection_requests` `UPDATE` policy (`1718-1726`) and trigger `protect_connection_request_immutable_fields` (`1400-1430`) fail to enforce `OLD.status = 'pending'`, and `send_connection_request_safe` (`2316-2319`) resets any existing row back to `status = 'pending'` on conflict. A rejected sender can immediately re-send requests indefinitely unless blocked. Additionally, a receiver can directly `PATCH status = 'accepted'` via PostgREST without creating a match.
  3. **Soft-deleted DM history remains readable:** `Match participants can view messages` (`1764-1772`) omits `created_at > m.user1_deleted_at / m.user2_deleted_at`, exposing messages deleted via `delete_chat_for_me` to direct PostgREST queries.
  4. **Reactions ignore blocks & soft-delete:** `toggle_message_reaction` (`2719-2731`) allows toggling/changing reactions in 1:1 DMs without checking `public.blocks` or `user1_deleted_at`/`user2_deleted_at`. (Also `matches` `DELETE` `1757-1759` hard-deletes a match for both sides directly.)
- **Theoretical Attack Scenario:** User A rejects User B's connection request; User B scripts a `PATCH` or `send_connection_request_safe` call every few seconds to spam new pending requests into User A's inbox. When User A blocks User B, User B receives an instant Realtime `blocks` event identifying User A.
- **Preconditions:** Authenticated active account.
- **Potential Impact:** Anti-stalking privacy failure (`blocks`), persistent unwanted contact despite rejection, and read/react access contradicting soft-delete/block guarantees.
- **Recommended Fix:**
  1. Restrict `blocks` `SELECT` strictly to `blocker_id = (select auth.uid()) AND private.is_active_user()`, remove `blocks` from client `blocked_id` subscriptions/Realtime, and enforce mutual block invisibility on server RPCs/views (`get_nearby_users` & room queries).
  2. Enforce `OLD.status = 'pending'` in `protect_connection_request_immutable_fields` (allow `accepted` transition only via `accept_connection_request` GUC) and make `send_connection_request_safe` fail/cooldown when prior status is `rejected`.
  3. Add `AND (CASE WHEN m.user1_id = auth.uid() THEN m.user1_deleted_at IS NULL OR messages.created_at > m.user1_deleted_at ELSE m.user2_deleted_at IS NULL OR messages.created_at > m.user2_deleted_at END)` inside `messages` `SELECT` RLS and add block + cutoff checks inside `toggle_message_reaction`.

---

### [SEC-07] Email Verification Enforcement Gaps, Mutable `users.email`, and Spoofable Client `isOAuthUser`
- **Severity:** **HIGH** | **Confidence:** **Confirmed (Static SQL & Flutter Audit)** *(Actual exposure depends partly on live Supabase `Confirm Email` setting)*
- **Affected Locations:**
  - `supabase_schema.sql:288-301` (`private.is_active_user`)
  - `supabase_schema.sql:973-1044` (`protect_user_sensitive_columns`), `1581-1606` (`handle_new_user`)
  - `lib/features/auth/data/repositories/auth_repository.dart:52-54,320-348` (`hasOAuthProvider`)
  - `lib/main.dart:200` (`AuthWrapper` email verification gate)
- **Description:**
  1. `private.is_active_user()` (`288-301`) only checks `is_banned = FALSE AND is_deleted = FALSE` — it does **not** require `auth.users.email_confirmed_at IS NOT NULL`.
  2. On the client, `main.dart:200` bypasses `EmailVerificationScreen` if `user.isOAuthUser` is `true`, which delegates to `AuthRepository.hasOAuthProvider(user, 'google')` (`auth_repository.dart:342-345`) inspecting user-editable `user.userMetadata?['iss']`. An unconfirmed user holding a session can call `updateUser(data: {'iss': 'google'})` to bypass the client UI gate, and all backend RLS/RPCs allow their requests regardless.
  3. `protect_user_sensitive_columns()` (`973-1044`) never prevents `NEW.email` updates by the user, allowing any user to `PATCH` `public.users.email` to any string (e.g., an admin/victim email) to spoof the address displayed in `AdminPortalScreen`, while `auth.users.email` / `email_confirmed_at` updates have no `AFTER UPDATE` sync trigger to `public.users`.
- **Theoretical Attack Scenario:** If Supabase Auth permits unconfirmed sessions (or `Confirm Email` is toggled off), an attacker signs up with an unowned email, spoofs `user_metadata.iss = 'google'` (or calls PostgREST directly), and gains full discovery/chat access while also altering `public.users.email` to impersonate someone else in moderation logs/admin views.
- **Preconditions:** Active session token (for unconfirmed flow, depends on Supabase Auth `Confirm Email` setting; `users.email` spoofing works for any authenticated user).
- **Potential Impact:** Unverified account abuse, client verification-screen bypass, and email spoofing in admin portal.
- **Recommended Fix:**
  1. Ensure **Confirm email** is enabled in Supabase Auth Dashboard AND enforce `EXISTS (SELECT 1 FROM auth.users au WHERE au.id = u.id AND au.email_confirmed_at IS NOT NULL)` in `private.is_active_user()`.
  2. Remove the `userMetadata?['iss']` check from `AuthRepository.hasOAuthProvider()` (`342-345`); rely strictly on server-verified `appMetadata['provider']` / `appMetadata['providers']` / `identities`.
  3. Prevent non-admins from updating `public.users.email` in `protect_user_sensitive_columns()` and add an `AFTER UPDATE OF email, email_confirmed_at ON auth.users` trigger syncing to `public.users`.

---

### [SEC-08] Wildcard Media URL Validation (`*.r2.dev`, `*.supabase.co`, Unanchored `appleid.apple.com`)
- **Severity:** **MEDIUM** | **Confidence:** **Confirmed (Static SQL & Dart Audit)**
- **Affected Locations:**
  - `supabase_schema.sql:401-456` (`is_valid_media_url`)
  - `lib/core/utils/input_sanitizer.dart:90-106` (`isSafeNetworkMediaUrl`)
- **Description:**
  - Server SQL regexes `^https://([a-z0-9-]+\.)?r2\.dev/[^?#]+` (`424`) and `^https://[a-z0-9-]+\.supabase\.co/storage/v1/object/(public|sign)/avatars/[^?#]+` (`436`) accept **any** third-party R2 bucket or Supabase project as long as the path begins with `<folder>/<attacker_uid>/`.
  - Client `input_sanitizer.dart:104` checks `host.endsWith('appleid.apple.com')` without a leading dot, accepting lookalike hosts such as `evilappleid.apple.com` (though server trigger regex `450` rejects that specific host on DB write).
- **Theoretical Attack Scenario:** A malicious user creates their own Cloudflare R2 bucket (`pub-attacker.r2.dev`), uploads an arbitrary file or tracking endpoint at `/profiles/<their_uid>/avatar.jpg`, and saves that URL in their profile or DM. Every victim client viewing the profile/chat automatically fetches the URL from the attacker's R2 bucket, leaking victim IP addresses, fetch timestamps, and User-Agent/client metadata.
- **Preconditions:** Authenticated user account.
- **Potential Impact:** Third-party IP logging / user tracking pixel, external content hosting bypassing R2 size/MIME rules.
- **Recommended Fix:** Pin exact hostnames (`pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev` and `lmbilqgougwqazkdsxaq.supabase.co`, or configured custom domain) in `is_valid_media_url` and `isSafeNetworkMediaUrl`, and fix `host == 'appleid.apple.com' || host.endsWith('.appleid.apple.com')`.

---

### [SEC-09] Pre-Auth OAuth Account Enumeration & Target-Keyed Lockout in `get_auth_provider_for_email`
- **Severity:** **MEDIUM** | **Confidence:** **Confirmed (Static SQL & Dart Audit)**
- **Affected Locations:**
  - `supabase_schema.sql:730-797` (`get_auth_provider_for_email`)
  - `lib/features/auth/data/repositories/auth_repository.dart:137-209,282-295,519-528,628-633,652-668,686-689,718-733,753-758`
- **Description:** `get_auth_provider_for_email` is callable by `anon` (`797`), returns `'google'` or `'apple'` for registered accounts, and rate-limits solely by `lookup_key = v_clean` (target email, `748-763`) with no caller/IP quota. Meanwhile, `signUp` (`280-294`) exposes whether an email is already registered with password auth, and Web/fallback `signInWithOAuth` flows (`628-633,686-689,753-758`) plus repeat Apple Sign-In when `credential.email` is null (`716`) skip provider-conflict checks.
- **Theoretical Attack Scenario:** An unauthenticated script queries `get_auth_provider_for_email` across a breach/target email list (`<= 10` probes per email every 5 minutes, unlimited distinct emails) to identify which targets hold Google/Apple-linked AroundU accounts — or sends 11 requests for a victim's email every 5 minutes to disable OAuth hint UX for that target. Note also that OAuth email hijacking/linking depends on Supabase **Automatic Identity Linking** dashboard config (Unverified).
- **Preconditions:** None (anonymous endpoint + public anon key).
- **Potential Impact:** Account/provider enumeration and trivial per-target rate-limit exhaustion.
- **Recommended Fix:** Move provider conflict checks behind an Edge Function gated by Cloudflare Turnstile / CAPTCHA + IP-based rate limiting, use generic authentication error messages on password login/reset, and verify **Automatic Identity Linking** configuration in Supabase Auth Dashboard.

---

### [SEC-10] Schema & Security-Control Drift Between `supabase_schema.sql` and Deployment Upgrade Scripts
- **Severity:** **MEDIUM** | **Confidence:** **Confirmed (Static SQL & Docs Audit)**
- **Affected Locations:** `DEPLOYMENT_GUIDE.md:11`, `fix_schema_and_security.sql`, `supabase_scalability_and_cost_optimization.sql` vs `supabase_schema.sql`.
- **Description:** `DEPLOYMENT_GUIDE.md:11` instructs operators updating existing databases to apply `fix_schema_and_security.sql` and `supabase_scalability_and_cost_optimization.sql`. Both scripts are outdated relative to `supabase_schema.sql`: they lack the `private` schema, define `consume_rate_limit` (granted `TO authenticated`!) instead of `consume_user_rate_limit` (causing `r2-presign` rate limits to fail open!), lack `user1_deleted_at`/`user2_deleted_at` guards (`fix_schema_and_security.sql:724-760`), lack `delete_chat_for_me` & `purge_deleted_chat_data`, lack advisory locks in `accept_connection_request` & `send_like_and_check_match`, and set `REPLICA IDENTITY FULL` on `messages` & `proximity_room_messages`.
- **Potential Impact:** Running the upgrade scripts instead of reconciling changes from `supabase_schema.sql` leaves critical rate-limit and chat-deletion protections missing in production.
- **Recommended Fix:** Consolidate all hardened SQL into idempotent versioned Supabase CLI migrations (`supabase/migrations/*`), remove stale drift from `fix_schema_and_security.sql`/`supabase_scalability_and_cost_optimization.sql`, and verify applied schema state in live DB.

---

### [SEC-11] Message Tampering: Shared `is_starred` Overwrite, Silent Edits, & Unbounded `reply_to` / `interests[]`
- **Severity:** **MEDIUM** | **Confidence:** **Confirmed (Static SQL Audit)**
- **Affected Locations:** `supabase_schema.sql:1475-1521, 1530-1569, 1236-1305, 1092-1095, 1795-1810, 1871-1879`
- **Description:**
  1. `protect_message_immutable_fields` does not guard `is_starred`, allowing either match participant to flip or remove the peer's starred flag on any message.
  2. Senders can `PATCH` sent `messages` or `proximity_room_messages` to silently rewrite `text`, `media_url`, `type`, or flip `is_deleted` back to `FALSE` without an `edited_at` flag/audit or block check.
  3. `reply_to JSONB` is never size- or schema-validated (`send_direct_message` / `validate_*_message_write`), allowing oversized JSONB payloads or spoofed quoted sender text; `users.interests[]` bounds count (`<= 25`) without per-tag length validation.
- **Recommended Fix:** Lock down direct `messages` / `proximity_room_messages` `UPDATE` (allow only soft-delete `is_deleted=true, text='This message was deleted', media_url=NULL` by sender and `is_read` via `mark_match_messages_read`), move `starred` state to per-user arrays/tables, validate `reply_to` keys & size (`pg_column_size(reply_to) <= 1024`), and enforce `char_length(interest) <= 50`.

---

### [SEC-12] Admin Moderation Non-Atomic Ban/Audit Handling, 404 Direct Fallback, & Unlogged Room Deletion
- **Severity:** **MEDIUM** | **Confidence:** **Confirmed (Static Edge Function, Client & Web Audit)**
- **Affected Locations:**
  - `supabase/functions/admin-moderation/index.ts:145-236`, `12-48`
  - `supabase/functions/r2-presign/index.ts:38-74`
  - `lib/features/admin/data/repositories/admin_repository.dart:195-294`
  - `cors.json:1-9`, `web/index.html:10`
- **Description:**
  1. `admin-moderation` `set_ban_status` updates `public.users.is_banned` *before* calling `auth.admin.updateUserById` (`145-160`), with no DB rollback if the Auth ban fails; `signOut(targetUserId, 'global')` failures are ignored (`164-166`); and `admin_audit_logs` insert failures are silently logged or ignored (`175,200,228`). `set_verification_status` (`182-208`) toggles `public.users.is_email_verified` independently of `auth.users`.
  2. `AdminRepository` (`204-288`) falls back to direct client DB writes on `404` (losing Auth-level ban & audit trail if `admin-moderation` isn't deployed), and `deleteProximityRoom` (`291-294`) deletes the DB row directly without calling `r2-presign` `delete_room_media` or writing an audit log entry.
  3. Web CSP (`web/index.html:10`) permits `'unsafe-eval'`, `'wasm-unsafe-eval'`, `'unsafe-inline'`, `http://localhost:*`, `ws://*`, wildcard `https://*.r2.dev`, `https://*.supabase.co`, and `data:` in `connect-src` (note CanvasKit/Flutter Web often needs `wasm-unsafe-eval`, but `'unsafe-eval'`, `http://localhost:*`, `ws://*`, and wildcard hosts should be tightened for production hosting). Edge functions allow `localhost`/`127.0.0.1` CORS while `ALLOWED_ORIGINS` is unset; `cors.json` still has `AllowedOrigins: ["*"]`.
- **Recommended Fix:** Ban in Supabase Auth *before* (or compensate on failure of) `public.users`, fail or alert on `admin_audit_logs` failure, remove client fallback writes in `AdminRepository` once `admin-moderation` is verified deployed, route admin room deletion through an Edge Function (logging audit event + purging R2 room media), set `ALLOWED_ORIGINS` and tighten `cors.json` + production CSP before launching Web.

---

### [SEC-13] Plaintext Local Secrets & Legacy Firebase Keys Retained in Git History
- **Severity:** **MEDIUM** | **Confidence:** **Confirmed (Workspace & Git History Scan)**
- **Affected Locations:** `functions/.env` (untracked), `android/key.properties` & `android/app/upload-keystore.jks` (untracked), Git commits `a7a96949`..`f8d001b2` & `d3e708ab`.
- **Summary:** Plaintext R2 secrets (`R2_ACCOUNT_ID=7596...****`, `R2_ACCESS_KEY_ID=2559...****`, `R2_SECRET_ACCESS_KEY=a42f...****`) sit in `functions/.env`, keystore credentials (`arou...****`) sit in `android/key.properties`, and deleted Firebase keys (`AIza...****`) remain in Git history. Full masked details and remediation steps appear in [AROUNDU_SECRET_SCAN.md](file:///c:/Users/admin/StudioProjects/AroundU/AROUNDU_SECRET_SCAN.md).

---

### [SEC-14] Unauthenticated Typing Broadcast Channels & Client/Mobile Hardening Gaps
- **Severity:** **LOW** | **Confidence:** **Confirmed (Static Flutter & Mobile Config Audit)**
- **Affected Locations:**
  - `lib/features/chat/data/repositories/chat_repository.dart:271-326` (Public Realtime Broadcast `'typing:$matchId'` — no private channel Authorization/RLS, anyone knowing `matchId` can observe/inject typing events).
  - `lib/core/config/supabase_config.dart:38-45` (Uses default `SharedPreferences` / Web `localStorage` for Supabase JWT & refresh tokens rather than `flutter_secure_storage` backed by iOS Keychain / Android EncryptedSharedPreferences/Keystore).
  - `lib/features/connections/presentation/widgets/connection_intro_sheet.dart:164-173`, `lib/features/onboarding/presentation/screens/profile_setup_screen.dart:183-196`, `lib/features/auth/data/repositories/auth_repository.dart:379,694,763` (Surface raw `$e` / `PostgrestException.message` text in UI messages).
  - `lib/features/safety/data/repositories/block_service.dart:46-58` (Logs `block_user_safe` RPC warning and falls back silently without throwing if block fails, risking false "user blocked" UI state).
  - `lib/features/settings/presentation/screens/settings_screen.dart:1079-1084,1183-1205` (Deletes R2 media *before* `deleteCurrentUser()` RPC; OAuth users only type `"DELETE"` without fresh Google/Apple re-authentication via `reauthenticateWithGoogle()`).
  - `android/app/src/main/AndroidManifest.xml:20,45-53` & `ios/Runner/Info.plist` (Custom URL scheme `aroundu://login-callback` is active while verified HTTPS App Links / Universal Links are deferred; PKCE protects authorization-code exchange without verifier, though verified domain links are stronger against local intent hijacking).
- **Recommended Fix:** Enable Supabase Private Channels + Realtime RLS for `typing:$matchId`; migrate mobile `Supabase.initialize(authOptions: FlutterAuthClientOptions(localStorage: ...))` to hardware-backed `flutter_secure_storage`; run storage deletion *after* or server-side on account deletion; enforce fresh OAuth re-auth before deletion; map internal exceptions to fixed user-friendly messages; configure verified App Links / Universal Links when domain is ready.

---

### [SEC-15] Outdated Direct Dependencies & Discontinued Dev Packages (Phase 8)
- **Severity:** **LOW** | **Confidence:** **Confirmed (`flutter pub outdated --no-transitive`)**
- **Affected Locations:** `pubspec.yaml`, `pubspec.lock`
- **Observed Outdated Direct Dependencies (`flutter pub outdated`):**
  - `cached_network_image`: `3.4.1` -> latest `4.1.1` (`4.0.3` resolvable)
  - `flutter_local_notifications`: `17.2.4` -> latest `23.0.4`
  - `flutter_riverpod`: `2.6.1` -> latest `3.5.0`
  - `geolocator`: `12.0.0` -> latest `14.1.2`
  - `google_fonts`: `8.2.1` -> latest `9.0.0`
  - `google_sign_in`: `6.3.0` -> latest `7.2.0`
  - `intl`: `0.19.0` -> latest `0.20.3` (`0.20.2` resolvable)
  - `riverpod_annotation`: `2.6.1` -> latest `4.0.8`
  - Discontinued dev packages flagged by pub: `build_resolvers`, `build_runner_core`.
- **Additional SDK / Permission Notes:**
  - `pubspec.lock` pins `supabase_flutter` (`2.18.3` / `gotrue` `2.27.3` / `postgrest` `2.9.1`), `sign_in_with_apple` (`8.2.0`), `shared_preferences` (`2.5.6`), `image_picker` (`1.2.4`), `crypto` (`3.0.8`), `http` (`1.6.0`), transitive `dart_jsonwebtoken` (`3.4.1`), `pointycastle` (`4.0.0`), `sqflite` (`2.4.6`), `url_launcher` (`6.3.3`).
  - Android declares `ACCESS_BACKGROUND_LOCATION` and `FOREGROUND_SERVICE_LOCATION` (`AndroidManifest.xml:5,7`); iOS declares `UIBackgroundModes: location` (`Info.plist`). Ensure store policy review justification matches actual runtime usage or narrow to foreground-only if background radar tracking is unnecessary.
- **Recommended Fix:** Review security advisories (e.g., via `osv-scanner` / GitHub Dependabot against `pubspec.lock` & `functions/package-lock.json` if retained), upgrade major/minor packages cleanly with regression testing, and confirm whether background location permissions are genuinely required.

---

## 4. Phase 9: Local Validation & Unverified External Scope

### 4.1 Static & Automated Test Checks Executed Locally (Read-Only)
- `flutter analyze --no-pub`: **Passed (`No issues found!`, 50.7s).**
- `flutter test --no-pub`: **`+144: All tests passed!`** across 22 test files in `test/`.
  - **Scope Note:** All 22 suites execute against local mocks (`_MockHttpClient`, fake repositories, synthetic tokens) — they validate client logic, email bounce guards, storage routing, and UI safety controls locally, and **do not** verify live Supabase RLS, Postgres triggers, Edge Function deployment, or Auth configuration.
- Confirmations via Code Trace Proof: Every finding marked **Confirmed** above (`SEC-01` through `SEC-15`) was verified directly from source/SQL/APK/JS/config inspection with zero reliance on external probing or destructive payloads.

### 4.2 Controls That Could Not Be Audited (No Live Cloud Console / Runtime Access)
The following security-critical settings reside in hosted Supabase / Cloudflare / Apple / Google consoles and **must be verified manually**:
1. **Supabase Auth Dashboard:** Whether **Confirm Email** is ON, whether **Automatic Identity Linking** is ON or OFF (critical to prevent unverified account pre-hijacking!), **Leaked Password Protection**, Auth rate-limit thresholds / Turnstile CAPTCHA, and custom SMTP (SPF/DKIM/DMARC).
2. **Live PostgreSQL Database (`lmbilqgougwqazkdsxaq`):** Which SQL script(s) (`supabase_schema.sql` vs `fix_schema_and_security.sql` / `scalability`) are actually applied right now, whether `pg_cron` is active (`cleanup_stale_ephemeral_data`), and exact PostgreSQL `pg_proc`/`pg_policy` definitions on production.
3. **Deployed Edge Functions & Runtime Env:** Whether `r2-presign` and `admin-moderation` are currently deployed, whether `SUPABASE_SERVICE_ROLE_KEY`, `CRON_SECRET`, and `ALLOWED_ORIGINS` are populated, and whether external cron executes `cleanup_expired_room_media`.
4. **Live Cloudflare R2 (`aroundu-media`):** Whether `r2-lifecycle.json` (90-day `chats/` expiration) and restricted CORS (`cors.json`) are applied on Cloudflare, and whether legacy Firebase functions/project (`aroundu-f57a3`) have been decommissioned.
5. **Live Supabase Storage (`avatars`):** Confirm legacy bucket `avatars` is private (or emptied/deleted) so older migrated media cannot be enumerated anonymously.
