# AroundU – API, RPC & Edge Function Security Audit (`AROUNDU_API_AUDIT.md`)

**Assessment Date:** 2026-12-04  
**Scope:** Supabase Deno Edge Functions (`r2-presign`, `admin-moderation`), PostgREST Table Endpoints (`/rest/v1/*`), PostgreSQL RPC Endpoints (`/rest/v1/rpc/*`), Supabase Realtime Channels, and Legacy Firebase Cloud Functions (`functions/index.js`).

---

## 1. Supabase Edge Functions Inventory & Control Matrix

Note: `supabase/config.toml:1-7` sets `verify_jwt = false` on **both** `r2-presign` and `admin-moderation`, delegating JWT validation inside each handler via `supabase.auth.getUser(token)` after handling `OPTIONS` CORS preflight. While this avoids CORS preflight failures, any misconfiguration or early branch before `getUser` becomes critical.

### 1.1 `supabase/functions/r2-presign/index.ts` (853 lines)

| Action / Entry Point | Auth Check | Authorization / Ownership | Input Validation | Rate Limit | Identified Issues |
|---|---|---|---|---|---|
| `upload` (`816-848`) | Bearer JWT -> `getUser(token)` (`494-508`), blocks `is_banned` / `is_deleted` (`511-522`) | Key must match `<folder>/<callerUid>/<file>` (`794-800`) | Folder in `{profiles,posts,chats}`, MIME/ext whitelist (`image/jpeg,png,webp,gif`), size `1..10 MB`, safe filename (`257-295`) | `consume_user_rate_limit('r2_upload', 30, 600)` (**FAIL-OPEN** on `PGRST202` or missing `serviceRoleKey`, `526-542`) | **HIGH (`SEC-05`)**: Rate limit fails open on `PGRST202` / absent `serviceRoleKey`; objects stored publicly on `r2.dev` with client-picked timestamp names (`SEC-04`). |
| `upload_batch` (`730-787`) | Same as `upload` | Each item must belong to `callerUid` (`746-754`) | Up to `MAX_BATCH_UPLOAD_ITEMS = 10` validated specs (`732-760`) | Counts as **1** hit instead of `items.length` (`528-533`) | **HIGH (`SEC-05`)**: Effective burst up to 300 × 10 MB = 3 GB per 10 min; DB doesn't track unreferenced orphans. |
| `delete` (`802-814`) | Same as `upload` | Path prefix `<folder>/<callerUid>/<file>` (`794-800`) | `isSafeStorageKey(key)` (`213-231`) | `r2_delete` (`60 / 600s`, fail-open on `PGRST202`) | **LOW**: If client deletes a photo still referenced by another match/record, DB pointer isn't validated before R2 delete. |
| `delete_user_media` (`596-611`) | Same as `upload` (allows `is_deleted = true`, `520`) | Always scopes to `callerUid` prefixes (`profiles|posts|chats/<callerUid>/`) | N/A | `r2_delete` (`60 / 600s`, fail-open) | **LOW**: Lists/deletes via R2 S3 API; paginated (`1000` keys loop `377-419`) up to function timeout. |
| `delete_room_media` (`613-655`) | Same as `upload` | Checks `roomRow.creator_id === callerUid` OR `is_admin_user()` (`629-634`) | `UUID_REGEX` on `roomId` (`615`) | `r2_delete` (`60 / 600s`, fail-open) | **MEDIUM**: Non-admin creator can also delete media sent by *other* users in that room (hardcoded cap `limit(500)` may miss older messages). |
| `delete_match_media` (`657-728`) | Same as `upload` | Checks match participant OR `is_admin_user()` (`674-679`) | `UUID_REGEX` on `matchId`, optional `deletedOnly` boolean (`659-660`) | `r2_delete` (`60 / 600s`, fail-open) | **HIGH (`SEC-04`)**: When `deletedOnly` is `false`/omitted, ANY single participant deletes **both** users' R2 media in the match (`706-725`); `limit(500)` cap. |
| `cleanup_expired_room_media` (`545-594`) | Either constant-time `x-cron-secret === CRON_SECRET` OR JWT + `is_admin_user()` (`484-488,546-550`) | Admin or Cron secret | N/A | Skipped when `isCronAuthorized` (`493`) | **MEDIUM**: Requires `SUPABASE_SERVICE_ROLE_KEY`; depends on external cron (not scheduled in repo). Max `100` rooms / `1000` msgs per run. |

**CORS Policy (`resolveCorsHeaders`, `r2-presign:38-74` & `admin-moderation:12-48`):**
- When `ALLOWED_ORIGINS` env var is configured, only listed origins (plus localhost if `ALLOW_LOCALHOST_CORS=true`) receive `Access-Control-Allow-Origin`.
- **Risk (`SEC-12`):** When `ALLOWED_ORIGINS` is unset ("pre-domain mode"), any `http://localhost:*` or `http://127.0.0.1:*` origin is allowed. Failure to set `ALLOWED_ORIGINS` in production permits cross-origin invocation from arbitrary local scripts/pages (note: native clients bypass CORS regardless).

---

### 1.2 `supabase/functions/admin-moderation/index.ts` (243 lines)

| Action | Auth Check | Authorization | Input Validation | Audit Logging | Identified Issues |
|---|---|---|---|---|---|
| `set_ban_status` (`110-180`) | Bearer JWT -> `getUser(token)` (`80-90`) | Queries `users.is_admin`, `!is_banned`, `!is_deleted`, OR `app_metadata.role === 'admin'`, plus `authErr` guard (`92-104`); rejects self-ban (`116-118`) | `UUID_REGEX` on `targetUserId`; `isBanned` boolean; `targetUserId !== adminId` (`113-121`) | Inserts `admin_audit_logs`, swallows `auditErr` (`169-177`) | **MEDIUM (`SEC-12`)**: Updates `public.users` BEFORE `auth.admin.updateUserById` (`145-160`) with no rollback if Auth fails; swallows `signOut` errors (`164-166`) & `auditErr` (`175-177`). |
| `set_verification_status` (`182-208`) | Same as above | Same admin verification | `UUID_REGEX`, boolean `isVerified` | Inserts `admin_audit_logs`, **ignores return error** (`200-205`) | **MEDIUM (`SEC-07`/`SEC-12`)**: Updates `public.users.is_email_verified` without updating `auth.users` email confirmation state. |
| `update_report_status` (`210-236`) | Same as above | Same admin verification | `UUID_REGEX`, status enum (`pending,reviewed,resolved,resolved_banned,dismissed`) (`213-217`) | Inserts `admin_audit_logs`, **ignores return error** (`228-233`) | **LOW (`SEC-12`)**: Silent audit log failure if DB insert errors. |

---

## 2. Exposed PostgreSQL RPC Endpoints (`/rest/v1/rpc/*`)

| RPC Name & File Line | Caller Role | Auth / Active Check | Input Validation & Ownership | Rate Limit | Security Issues |
|---|---|---|---|---|---|
| `get_auth_provider_for_email(TEXT)` (`supabase_schema.sql:730-797`) | `anon, authenticated` | **None (Anonymous!)** | Lowercase/trim, length `<= 254` | Target-email keyed (`10 / 5 min`), NO IP/caller throttling | **MEDIUM (`SEC-09`)**: OAuth provider enumeration (`google`/`apple`); victim target key can be locked out after 11 calls/5min. |
| `get_nearby_users(DOUBLE, DOUBLE, DOUBLE, UUID)` (`509-589`) | `authenticated` | `is_active_user()`; checks `requesting_user_id <> v_uid` | Radius clamped `0.1..10.0` km; `LIMIT 100` | **None** | **HIGH (`SEC-02`)**: Accepts arbitrary `(lat, lng)`; enables global coordinate sweep & 150m grid boundary crossing tracking. |
| `get_nearby_proximity_rooms(DOUBLE, DOUBLE, DOUBLE)` (`592-666`) | `authenticated` | `is_active_user()` | Radius capped at `10000.0` m; `LIMIT 50` | **None** | **HIGH (`SEC-02`/`SEC-03`)**: Accepts arbitrary `(lat, lng)`; leaks rooms created by Ghost-Mode users and `creator_id`. |
| `get_profiles_summary(UUID[])` (`2101-2170`) | `authenticated` | Not banned/deleted (`2130-2136`) | `LIMIT 500`, filters blocks (`2159-2163`) | **None** | **HIGH (`SEC-02`)**: BOLA / Privacy Leak — returns `is_ghost_mode`, `is_banned`, `is_deleted`, `last_active`, `likes_count` for up to 500 arbitrary UUIDs without match/proximity relationship. |
| `delete_user_account()` (`671-728`) | `authenticated` | Blocks `is_banned = TRUE` (`685-690`) | Uses `auth.uid()` | **None** | **HIGH (`SEC-01`)**: Deletes incoming `reports` & `blocks` before removing `auth.users`, allowing reported/blocked users to wipe records and re-register. |
| `accept_connection_request(UUID)` (`802-932`) | `authenticated` | `is_active_user()`; checks `req.receiver_id = v_uid` | `status = 'pending'`, advisory lock (`853-855`), block/active checks | **None** | **LOW**: Good advisory lock & dedup; missing check on direct PostgREST `UPDATE status='accepted'` elsewhere (`SEC-06`). |
| `block_user_safe(UUID)` (`933-968`) | `authenticated` | `is_active_user()` | Rejects null or `p_blocked_id = v_uid` | **None** | **INFO**: Does not auto-delete match R2 media on server (`r2-presign` called separately by client). |
| `send_like_and_check_match(UUID)` (`2173-2245`) | `authenticated` | `is_active_user()` | Checks target not banned/deleted/blocked; advisory lock (`2210`) | **None** | **LOW**: Unthrottled mass liking/scanning; returns boolean indicating reverse like without matching if blocked? No, checks blocks first (`2200`). |
| `send_connection_request_safe(UUID, TEXT)` (`2247-2326`) | `authenticated` | `is_active_user()` | Trims/checks intro `1..500`, checks deleted/banned/blocked/matched | **None** | **HIGH (`SEC-06`)**: `ON CONFLICT DO UPDATE SET status = 'pending'` (`2316-2319`) resurrects `rejected` requests into `pending`. |
| `send_direct_message(...)` (`2328-2417`) | `authenticated` | `is_active_user()`, participant + block check (`2370-2384`) | Text `<= 2000`, type enum, `is_valid_media_url`, no `reply_to` JSONB check | **None** | **MEDIUM (`SEC-08`/`SEC-11`)**: `reply_to` JSONB unvalidated; `media_url` wildcard host (`*.r2.dev`); no server rate limit. |
| `mark_match_messages_read(UUID)` (`2419-2464`) | `authenticated` | `is_active_user()`, participant check | Respects `user1_deleted_at`/`user2_deleted_at` | **None** | **INFO**: No block check on read receipt update (minor). |
| `delete_chat_for_me(UUID)` (`2466-2621`) | `authenticated` | `is_active_user()`, participant `FOR UPDATE` | Computes `v_cutoff`, sets `userX_deleted_at`, purges when both deleted | **None** | **HIGH (`SEC-06`)**: RLS on `messages` (`1764-1772`) still exposes pre-cutoff messages to single-side deleter via PostgREST until both delete. |
| `purge_deleted_chat_data(UUID)` (`2623-2685`) | `authenticated` | `is_active_user()`, participant `FOR UPDATE` | Checks `v_peer_deleted` or both timestamps present | **None** | **INFO**: Relies on client calling `r2-presign` first for media cleanup. |
| `toggle_message_reaction(UUID, TEXT, BOOLEAN)` (`2687-2738`) | `authenticated` | `is_active_user()`, participant (`ELSE`) or `is_user_in_room_range` (`IF`) | Emoji trimmed `<= 16` chars | **None** | **HIGH (`SEC-06`)**: DM branch omits `public.blocks` check & soft-delete timestamp filter; room branch inherits client-supplied `location` check (`SEC-03`). |
| `is_valid_media_url(...)` (`401-459`) | `authenticated` | N/A (`IMMUTABLE` utility) | Length `<= 1024`, no spaces/`..` | N/A | **MEDIUM (`SEC-08`)**: Allows arbitrary `*.r2.dev` and `*.supabase.co` hosts. |
| `is_admin_user()` (`264-286`) | `authenticated` | `SECURITY INVOKER` | Checks `users.is_admin` + active OR `app_metadata.role = 'admin'` | N/A | **INFO**: Safe read-only predicate (does not leak other users' admin flags). |
| *(Drift only)* `consume_rate_limit(TEXT, INT, INT)` (`fix_schema_and_security.sql:174-222`) | **`authenticated`** (in drift scripts!) | Checks `auth.uid()` | Clamps hits `30`/`60` | Self | **MEDIUM (`SEC-05`/`SEC-10`)**: Deprecated/dropped in `supabase_schema.sql:2790`; in drift DBs, `authenticated` users can self-burn or ignore since `r2-presign` calls `consume_user_rate_limit`. |

---

## 3. Supabase Realtime Attack Surface (`supabase_schema.sql:1920-1979`)

| Publication / Channel | Exposed To | Risk Assessment |
|---|---|---|
| `postgres_changes`: `public.blocks` (`REPLICA IDENTITY FULL`) | Any participant (`blocker_id` OR `blocked_id`) | **HIGH (`SEC-06`)**: Pushes instant `INSERT`/`DELETE` payloads to the **blocked** user revealing who blocked them (`BlockService.getBlockedUsersStream` subscribes on `blocked_id`). |
| `postgres_changes`: `public.likes`, `connection_requests`, `matches` (`REPLICA IDENTITY FULL`) | Authenticated subscribers passing RLS | **INFO**: Protected by table RLS (`sender_id`/`receiver_id`/`user1_id`/`user2_id`). Keep `REPLICA IDENTITY FULL` only if client filters rely on non-PK old/new fields. |
| `postgres_changes`: `public.messages` (`REPLICA IDENTITY DEFAULT`) | Match participants | **HIGH (`SEC-06`)**: Because `messages` SELECT RLS ignores `user1_deleted_at` / `user2_deleted_at`, Realtime delivers new messages cleanly, while direct PostgREST REST can still read soft-deleted history. |
| `postgres_changes`: `public.proximity_rooms`, `proximity_room_messages` | Users passing `is_user_in_room_range` | **HIGH (`SEC-03`)**: Bypassable via spoofed `users.location`; no `blocks` filter on room message SELECT/Realtime. |
| Broadcast channel `'typing:$matchId'` (`chat_repository.dart:294`) | **Public channel** (no Realtime RLS / private channel config) | **LOW (`SEC-14`)**: Any authenticated user who obtains or guesses a `matchId` UUID can subscribe to or spoof typing indicators in another user's 1:1 chat. |

---

## 4. Legacy Firebase Cloud Functions (`functions/index.js`)

Although `DEPLOYMENT_GUIDE.md:5` states `functions/` is a legacy reference artifact:
- `exports.getR2UploadUrl` (`functions/index.js:213-286`) uses Firebase `onCall` without App Check (`enforceAppCheck`) and only strips unsafe characters (`replace(/[^a-zA-Z0-9._-]/g, "_")`) without enforcing `profiles|posts|chats` allowlists, MIME/extension cross-checks, or upload size constraints in a signed header.
- **Recommendation:** Verify in Firebase Console whether any Cloud Functions remain deployed on `aroundu-f57a3`, and tear them down (`firebase functions:delete`) along with revoking legacy `functions/.env` R2 keys if unused.
