# AroundU – Supabase Database, RLS, Triggers & Storage Audit (`AROUNDU_RLS_AUDIT.md`)

**Assessment Date:** 2026-12-04  
**Files Audited:** `supabase_schema.sql` (2,790 lines), `fix_schema_and_security.sql` (1,864 lines), `supabase_scalability_and_cost_optimization.sql` (1,972 lines), `fix_email_bounce_cleanup.sql` (44 lines), `DEPLOYMENT_GUIDE.md` (140 lines).  
**Important Live-DB Caveat:** We audited the repository SQL files statically; live Supabase PostgreSQL schema/policies/extensions (`pg_cron`, role grants) were not inspected directly. Note also that `supabase_schema.sql` (`28-Nov-26`) has diverged significantly from `fix_schema_and_security.sql` & `supabase_scalability_and_cost_optimization.sql` (`27-Nov-26`).

---

## 1. Schema & RLS Matrix (`supabase_schema.sql`)

All 11 tables in `public` have `ENABLE ROW LEVEL SECURITY` (`supabase_schema.sql:200, 207, 220, 1613-1621`). There are no exposed custom SQL views in `supabase_schema.sql`. Helper functions for policy evaluation live in `private` (`CREATE SCHEMA private`, `REVOKE ALL FROM PUBLIC, anon; GRANT USAGE TO authenticated, service_role`, `232-234`).

| Table | Anon Access | Authenticated `SELECT` | Authenticated `INSERT` | Authenticated `UPDATE` | Authenticated `DELETE` | Realtime Publication & Replica Identity | Critical Security Verdict |
|---|---|---|---|---|---|---|---|
| `public.users` | None | Own row or admin (`1627-1629`) | Own `id = auth.uid()` (`1632-1634`) | Own row if `is_active_user()` or admin (`1638-1641`) | Own row if `is_active_user()` or admin (`1644-1646`) | **Excluded** from `supabase_realtime` (`1951-1953`); `DEFAULT` (`1922`) | **HIGH RISK**: Self-`DELETE` + `INSERT` bypasses blocks/reports (`SEC-01`); `email` unprotected on `UPDATE` (`SEC-07`); `location` spoofing (`SEC-03`). |
| `public.blocks` | None | `blocker_id = uid OR blocked_id = uid` (`1651-1653`) | `blocker_id = uid`, `blocked_id <> uid`, active (`1656-1662`) | None (no policy) | `blocker_id = uid` (`1665-1667`) | Included; `REPLICA IDENTITY FULL` (`1923`) | **HIGH RISK**: `blocked_id = uid` + Realtime leaks exact blocker identity & timestamp to blocked user (`SEC-06`). |
| `public.likes` | None | `sender_id = uid OR receiver_id = uid` (`1672`) | `sender_id = uid`, active, not blocked (`1677-1688`) | None | `sender_id = uid`, active (`1691-1693`) | Included; `REPLICA IDENTITY FULL` (`1924`) | **LOW**: Direct INSERT doesn't check banned/deleted target (unlike `send_like_and_check_match`). |
| `public.connection_requests` | None | `sender_id = uid OR receiver_id = uid` (`1698-1700`) | `sender_id = uid`, `status='pending'`, active, not blocked (`1703-1715`) | Sender (`status='pending'`) or receiver (`1718-1726`) | Sender or receiver, active (`1729-1731`) | Included; `REPLICA IDENTITY FULL` (`1925`) | **HIGH RISK**: Rejected request can be reset to `pending` by sender (`SEC-06`); receiver can set `accepted` without creating match; target banned/deleted unchecked on direct INSERT. |
| `public.matches` | None | Participant (active) or admin (`1737-1742`) | Denied (`WITH CHECK (false)`, `1746-1748`) | Participant, active (`1751-1754`) | Participant, active (`1757-1759`) | Included; `REPLICA IDENTITY FULL` (`1926`) | **MEDIUM**: Direct `DELETE` lets one party hard-delete match for both; `protect_match_immutable_fields` still allows peer `last_message` read flip (`1374-1387`). |
| `public.messages` | None | Match participant & active (`1764-1772`) | `sender_id = uid`, active, participant, not blocked (`1776-1791`) | Match participant & active (`1795-1810`) | `sender_id = uid` & active (`1813-1815`) | Included; `REPLICA IDENTITY DEFAULT` (`1930`) | **HIGH/MEDIUM**: SELECT ignores `user1_deleted_at`/`user2_deleted_at` (`SEC-06`); `is_starred` unprotected (`SEC-11`); sender can silently edit history & `reply_to` (`SEC-11`). |
| `public.proximity_rooms` | None | Admin OR active + `is_user_in_room_range` (`1821-1826`) | `creator_id = uid`, active, non-global unless admin (`1829-1835`) | Creator (active) or admin (`1838-1841`) | Creator (active) or admin (`1844-1846`) | Included; `REPLICA IDENTITY DEFAULT` (`1931`) | **HIGH RISK**: `is_user_in_room_range` trusts client-supplied `users.location` (`SEC-03`). |
| `public.proximity_room_messages` | None | Admin OR active + `is_user_in_room_range` (`1851-1856`) | `sender_id = uid`, active + `is_user_in_room_range` (`1860-1866`) | `sender_id = uid` & active (`1871-1874`) | `sender_id = uid` & active (`1877-1879`) | Included; `REPLICA IDENTITY DEFAULT` (`1932`) | **MEDIUM**: UPDATE/DELETE omit `is_user_in_room_range` (`SEC-03`); silent edits & unvalidated `reply_to` (`SEC-11`); blocked user's room messages visible via direct REST. |
| `public.reports` | None | Admin only (`1884-1886`) | `reporter_id = uid`, `reported_user_id <> uid`, active (`1890-1896`) | Admin only (`1899-1902`) | Admin only (`1905-1907`) | Excluded/Default (`1933`) | **HIGH RISK**: Deleted/re-created offender wipes incoming reports (`SEC-01`). |
| `public.admin_audit_logs` | None | Admin only (`1910-1912`) | Denied (`WITH CHECK (false)`, `1915-1917`) | None | None | Not published | **MEDIUM**: `admin-moderation` ignores insert failures (`admin-moderation:175,200,228`). |
| `public.security_rate_limits` | None | Denied (`USING (false)`, `210-213`) | Denied | Denied | Denied | Not published | **HIGH RISK in drift files**: `fix_schema_and_security.sql` exposes `consume_rate_limit` (`authenticated`), allowing key exhaustion; `supabase_schema.sql` fixes via `service_role`-only `consume_user_rate_limit`. |
| `public.auth_lookup_rate_limits` | None | Denied (`USING (false)`, `223-226`) | Denied | Denied | Denied | Not published | **MEDIUM**: Keyed per target email, enabling victim hint lockout & unlimited distinct-email probing (`SEC-09`). |
| `storage.objects` (`avatars`) | None | Own `owner` or `<prefix>/<uid>/%` (`1983-1993`) | Active + own prefix (`1996-2006`) | Active + own prefix (`2009-2019`) | Own `owner`/prefix (`2022-2032`) | N/A | **INFO**: Verify live `avatars` bucket visibility in Supabase Storage Dashboard (`public` vs `private`). |

---

## 2. Detailed Policy, Trigger & Function Vulnerabilities

### 2.1 Self-Deletion + Re-Creation Erases Blocks and Moderation Reports (`SEC-01`)
- **Lines:** `supabase_schema.sql:671-728` (`delete_user_account`), `1632-1646` (`users` INSERT/DELETE RLS), `2037-2095` (`cleanup_deleted_user_data`).
- **Root Cause:**
  1. `Admins or owners can delete profile` (`1644-1646`) permits any active user (`auth.uid() = id AND private.is_active_user()`) to run `DELETE FROM public.users WHERE id = auth.uid()` directly via PostgREST.
  2. Trigger `trg_cleanup_user_data` (`BEFORE DELETE ON public.users`, `2085-2089`) executes:
     - `DELETE FROM public.reports WHERE reporter_id = target_user_id OR reported_user_id = target_user_id;` (`2048-2049`)
     - `DELETE FROM public.blocks WHERE blocker_id = target_user_id OR blocked_id = target_user_id;` (`2069-2070`)
     It does **not** delete `auth.users` when triggered from `public.users` (`2075-2077` only goes `auth.users -> public.users`).
  3. `"Users can insert their own profile"` (`1632-1634`) only requires `id = auth.uid()`.
- **Consequence:** An active user can send `DELETE /rest/v1/users?id=eq.<own_uid>` followed by `POST /rest/v1/users` with the exact same JWT — wiping every abuse report filed against them and every block placed on them by victims in under a second.
- **SQL Fix:**
  - Restrict `public.users` `DELETE` policy solely to `private.is_admin_user() = true`.
  - In `delete_user_account()` & `cleanup_deleted_user_data()`, do **not** hard-delete `reports` where the departing user is `reported_user_id` or `blocks` where they are `blocked_id` without preserving an anonymized/hashed identifier or safety tombstone (at minimum, archive `reported_user_email_hash` / moderation flag before deleting the profile so repeat abusers cannot launder reports by deleting and re-registering).

### 2.2 `private.is_active_user()` & `protect_user_sensitive_columns()` Auth/Email Gaps (`SEC-07`)
- **Lines:** `supabase_schema.sql:288-301` (`private.is_active_user`), `973-1044` (`protect_user_sensitive_columns`), `1581-1606` (`handle_new_user`).
- **Details:**
  - `private.is_active_user()` checks `is_banned = FALSE AND is_deleted = FALSE` only; it does not check `auth.users.email_confirmed_at IS NOT NULL` (`295-300`).
  - `protect_user_sensitive_columns()` blocks `NEW.is_email_verified IS DISTINCT FROM OLD.is_email_verified` on `UPDATE` (`1019-1021`), **never checks `NEW.email IS DISTINCT FROM OLD.email`**, and there is no `AFTER UPDATE OF email, email_confirmed_at ON auth.users` trigger syncing verification or email changes from Supabase Auth to `public.users`.
- **SQL Fix:**
  - Protect `NEW.email` in `protect_user_sensitive_columns()` (`IF NEW.email IS DISTINCT FROM OLD.email THEN RAISE EXCEPTION ...`) unless `caller_is_admin` or internal sync GUC.
  - Add an `AFTER UPDATE OF email, email_confirmed_at ON auth.users` trigger syncing verified email & `is_email_verified` to `public.users`.
  - Add `EXISTS (SELECT 1 FROM auth.users au WHERE au.id = u.id AND au.email_confirmed_at IS NOT NULL)` inside `private.is_active_user()` (or enforce confirmed email universally in Supabase Auth).

### 2.3 `is_valid_media_url` Accepts Any `*.r2.dev` Bucket and Any `*.supabase.co` Project (`SEC-08`)
- **Lines:** `supabase_schema.sql:401-456`
- **Details:**
  - Line `424`: `v_url ~* '^https://([a-z0-9-]+\.)?r2\.dev/[^?#]+'` allows attacker-owned `*.r2.dev` buckets as long as the path starts with `profiles/<attacker_uid>/` or `chats/<attacker_uid>/`.
  - Line `436`: `v_url ~* '^https://[a-z0-9-]+\.supabase\.co/storage/v1/object/(public|sign)/avatars/[^?#]+'` allows arbitrary third-party Supabase projects.
- **SQL Fix:** Replace wildcard host patterns with explicit project hostnames (`^https://pub-3d6a6c8bdb6345febf47a6a91c927962\.r2\.dev/...` or custom domain, and `^https://lmbilqgougwqazkdsxaq\.supabase\.co/...`).

### 2.4 `blocks` Visibility & Realtime Disclosure (`SEC-06`)
- **Lines:** `supabase_schema.sql:1651-1653`, `1923`, `1939`.
- **Details:** `"Users can view blocks they are part of"` grants `SELECT` when `blocked_id = (select auth.uid())`, and `public.blocks` has `REPLICA IDENTITY FULL` in `supabase_realtime`. Both enable an abusive user to discover the exact user IDs of people who blocked them (and receive instant Realtime push notifications when blocked).
- **SQL Fix:** Restrict `public.blocks` `SELECT` policy strictly to `blocker_id = (select auth.uid()) AND private.is_active_user()` (and drop `blocks` from `supabase_realtime` or rely on server-side `get_nearby_users` / `send_direct_message` enforcement so blocked peers cannot query block rows directly).

### 2.5 `connection_requests` Rejected-Status Resurrection & Invalid Direct Transitions (`SEC-06`)
- **Lines:** `supabase_schema.sql:1400-1430`, `1703-1726`, `2314-2319`.
- **Details:**
  - `"Users can update connection requests"` (`1718-1726`) allows `sender_id = auth.uid() AND status = 'pending'` in `WITH CHECK` without enforcing `OLD.status = 'pending'` in `USING` or trigger. A sender whose request was `rejected` can `PATCH` it back to `pending`.
  - `send_connection_request_safe` (`2314-2319`) blindly overwrites `status = 'pending'` on `(sender_id, receiver_id)` conflict, also bypassing a receiver's `rejected` decision.
  - Receiver can directly `PATCH status = 'accepted'` via PostgREST without creating a match row (`accept_connection_request` RPC).
  - Direct `INSERT` (`1703-1715`) lacks checks for target `is_deleted` / `is_banned` / existing match (unlike `send_connection_request_safe`).
- **SQL Fix:** In `protect_connection_request_immutable_fields()`, forbid non-pending transitions (`IF OLD.status <> 'pending' THEN RAISE EXCEPTION ...`, and block direct `NEW.status = 'accepted'` unless called inside `accept_connection_request` via session GUC), and deny `send_connection_request_safe` when an existing row has `status = 'rejected'`.

### 2.6 `messages`, `proximity_room_messages`, and `matches` Protection Gaps (`SEC-03`, `SEC-06`, `SEC-11`)
- **Lines:** `supabase_schema.sql:1236-1305`, `1342-1391`, `1475-1570`, `1757-1815`, `1871-1879`, `2719-2731`.
- **Details:**
  - `Match participants can view messages` (`1764-1772`) ignores `m.user1_deleted_at` / `m.user2_deleted_at`.
  - `protect_message_immutable_fields` (`1475-1521`) does not guard `is_starred` (either participant can change `is_starred` globally for both users), does not restrict un-deleting `is_deleted` or silently rewriting message history, and `messages` UPDATE (`1795-1810`) does not check `NOT EXISTS (SELECT 1 FROM public.blocks ...)`.
  - `toggle_message_reaction` (`2719-2731`) fails to check `public.blocks` or soft-delete cutoffs on 1:1 DMs.
  - `reply_to JSONB` lacks schema/length validation in `validate_direct_message_write` & `validate_room_message_write`, and `users.interests[]` lacks per-element length limits in `validate_user_write` (`1092-1095`).
  - `Authenticated users can update room messages` (`1871-1874`) and `Users can delete own room messages` (`1877-1879`) omit `private.is_user_in_room_range`. `Anyone authenticated can view room messages` (`1851-1856`) does not exclude blocked senders in SQL.

### 2.7 `SECURITY DEFINER`, `search_path`, and Schema Drift (`SEC-10`)
- **`search_path` Audit:** Functions in `supabase_schema.sql` consistently specify explicit `SET search_path = ...` (either `public`, `public, auth`, `public, auth, extensions`, or `public, auth, private`). All helper/trigger functions correctly `REVOKE ALL FROM PUBLIC, anon, authenticated`.
- **Schema Drift (`DEPLOYMENT_GUIDE.md:11`):** Running `fix_schema_and_security.sql` + `supabase_scalability_and_cost_optimization.sql` leaves:
  - Missing `private` schema (helpers remain callable in `public`)
  - Missing `consume_user_rate_limit` (causes `r2-presign` rate limiter to fail open!) and insecure `GRANT EXECUTE ON consume_rate_limit TO authenticated`
  - Missing `user1_deleted_at` / `user2_deleted_at` protection in `protect_match_immutable_fields` (`fix_schema_and_security.sql:724-760`) and missing `delete_chat_for_me` / `purge_deleted_chat_data`
  - Missing advisory locks in `accept_connection_request` & `send_like_and_check_match`
  - `REPLICA IDENTITY FULL` on `messages` and `proximity_room_messages` (`fix_schema_and_security.sql:1798,1800`) and `users` still in `supabase_realtime` unless dropped.
