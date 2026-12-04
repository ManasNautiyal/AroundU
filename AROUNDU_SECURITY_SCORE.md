# AroundU – Application Security Scorecard (`AROUNDU_SECURITY_SCORE.md`)

**Assessment Date:** 2026-12-04  
**Methodology:** Scores (0–100) are derived strictly from static inspection of AroundU's codebase, SQL schema/triggers/RLS, Deno Edge Functions, mobile/web configurations, and build outputs (`lib/`, `supabase_schema.sql`, `supabase/functions/`, `android/`, `ios/`, `web/`). Controls depending on uninspected live dashboards (Supabase Auth settings, Cloudflare R2 live bucket config, `pg_cron`, runtime secrets) are factored cautiously where code leaves fallback or fail-open behavior.

---

## 1. Domain Security Scorecard

| Security Domain | Weight | Score | Rating | Key Strengths Observed | Key Deductions & Gaps (`SEC-*`) |
|---|---|---|---|---|---|
| **Authentication & Session Management** | 15% | **64 / 100** | Fair | PKCE OAuth (`AuthFlowType.pkce`), Apple nonce SHA-256 hashing, deliverable/disposable email checks, server-side `getUser(token)` verification in Edge Functions | Client `isOAuthUser` trusts editable `userMetadata['iss']` (`SEC-07`); `private.is_active_user()` doesn't check `email_confirmed_at`; pre-auth OAuth provider enumeration + target lockout (`SEC-09`); tokens in `SharedPreferences`/`localStorage` (`SEC-14`); OAuth delete lacks re-auth (`SEC-14`). |
| **Database, RLS & Integrity Triggers** | 25% | **58 / 100** | Needs Hardening | RLS enabled on all 11 tables; `private` schema helpers; explicit `SET search_path`; advisory locks in `accept_connection_request` & `send_like_and_check_match`; `likes_count`/`is_admin`/`is_banned` trigger guards | Self-`DELETE` + `INSERT` on `public.users` wipes incoming reports & blocks (`SEC-01`); `blocks` SELECT + Realtime exposes blockers (`SEC-06`); rejected `connection_requests` can be reset to `pending` (`SEC-06`); `messages` SELECT ignores soft-delete cutoffs (`SEC-06`); `users.email` mutable on `UPDATE` (`SEC-07`); schema drift in secondary SQL scripts (`SEC-10`); `is_starred`/history/`reply_to` unprotected (`SEC-11`). |
| **API, RPC & Edge Functions** | 15% | **62 / 100** | Fair | `r2-presign` validates UUID keys, MIME/ext match, and 10 MB `content-length`; `admin-moderation` verifies `is_admin` + active/auth flags and writes audit logs | `r2-presign` rate limit fails open on `PGRST202` or missing `serviceRoleKey`, plus `upload_batch` 10× multiplier (`SEC-05`); `delete_match_media` lets one user delete peer's media (`SEC-04`); `toggle_message_reaction` skips blocks (`SEC-06`); non-atomic ban rollback & 404 client fallback (`SEC-12`); `ALLOWED_ORIGINS` unset allows localhost CORS (`SEC-12`). |
| **Storage & Media Security** | 10% | **56 / 100** | Needs Hardening | AWS SigV4 presigned PUTs with signed `content-length` & `content-type`; SVG `data:` URIs blocked (`isSafeRasterDataUrl`); `avatars` RLS owner-scoped | Private 1:1 DM images served unauthenticated from public `*.r2.dev` with predictable epoch-ms keys (`SEC-04`); `is_valid_media_url` & client allow arbitrary `*.r2.dev` and `*.supabase.co` hosts (`SEC-08`); peer R2 deletion bypass (`SEC-04`). |
| **Location Privacy & Ghost Mode** | 15% | **52 / 100** | Needs Hardening | Server-side ~150m grid snapping (`fuzz_geography_point`) prevents naive point storage; client skips location writes in Ghost Mode; `get_nearby_users` excludes `is_ghost_mode = TRUE` | `get_nearby_users` & `get_nearby_proximity_rooms` accept arbitrary global `(lat, lng)` without rate limits, allowing city-wide scraping & grid-crossing tracking (`SEC-02`); `get_profiles_summary` leaks `is_ghost_mode` & `last_active` for any 500 UUIDs (`SEC-02`); Ghost Mode never clears stored `users.location` (`SEC-03`); GPS spoofing opens geofenced rooms worldwide (`SEC-03`). |
| **Messaging & Realtime Safety** | 10% | **60 / 100** | Fair | `users` removed from `supabase_realtime`; `messages` / `proximity_room_messages` on `REPLICA IDENTITY DEFAULT`; blocked DMs rejected in `send_direct_message` & insert RLS; `last_message` trigger protection | Public `'typing:$matchId'` broadcast without channel authorization (`SEC-14`); `blocks` Realtime alerts blocked users (`SEC-06`); silent message edits / unvalidated `reply_to` / shared `is_starred` (`SEC-11`); soft-deleted DM history readable via REST (`SEC-06`). |
| **Flutter Client & Mobile Hardening** | 5% | **74 / 100** | Good | Android `allowBackup="false"`, `fullBackupContent="false"`, `cleartextTrafficPermitted="false"`, `isMinifyEnabled=true`, no secrets leaked in `app-release.apk` or `main.dart.js`, `flutter analyze` clean | Web CSP allows `'unsafe-eval'` / `'unsafe-inline'` / `localhost` / wildcards (`SEC-12`); custom URL scheme before App/Universal Links (`SEC-14`); raw exception strings in UI (`SEC-14`); `BlockService` error swallowing (`SEC-14`); `ACCESS_BACKGROUND_LOCATION` broad permission. |
| **Infrastructure, Secrets & Supply Chain** | 5% | **68 / 100** | Fair | `.gitignore` covers `.env`, `key.properties`, `*.jks`; release APK/web JS contain no `service_role` or R2 secret keys; 144 local tests passing | Local plaintext `functions/.env` R2 keys & `android/key.properties` inside workspace (`SEC-S01`, `SEC-S02`); legacy Firebase keys in Git history (`SEC-S03`); unapplied drift between SQL files (`SEC-10`); 8 outdated direct dependencies & 2 discontinued dev packages (`SEC-15`). |

---

## 2. Overall Composite Security Score

$$\text{Weighted Score} = (64 \times 0.15) + (58 \times 0.25) + (62 \times 0.15) + (56 \times 0.10) + (52 \times 0.15) + (60 \times 0.10) + (74 \times 0.05) + (68 \times 0.05)$$

- **Calculation:** $9.60 + 14.50 + 9.30 + 5.60 + 7.80 + 6.00 + 3.70 + 3.40 = \mathbf{59.9 \approx 60 / 100}$
- **Overall Security Posture:** **60 / 100 — Moderate / Pre-Production Hardening Required**

### Score Interpretation & Path to >= 85 / 100
- Completing **P0** items (`SEC-01`, fail-closed `SEC-05`, peer media guard `SEC-04`, live Auth verification + trigger sync `SEC-07`) raises the baseline from **60 -> ~75**.
- Completing **P1** items (scraping/Ghost Mode/location clearing `SEC-02` & `SEC-03`, `blocks`/`connection_requests`/soft-delete RLS fixes `SEC-06`, authenticated chat media URLs `SEC-04`) raises the score into **85+ (Production-Ready)** territory.
- Completing **P2–P3** items (`SEC-08`..`SEC-15`) hardens defense-in-depth, audit integrity, CSP/CORS, token storage, and supply chain posture into the **90+** range.
