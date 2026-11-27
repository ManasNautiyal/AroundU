# AroundU Security Audit & Hardening Report

**Audit Date:** November 2026  
**Architecture:** Flutter (Android / iOS / Web) · Supabase (Postgres + PostGIS + Auth + Realtime + Storage + Deno Edge Functions) · Cloudflare R2 (`r2.dev`)

This report documents the comprehensive security architecture and all remediations applied across the database layer, Edge Functions, Flutter client, and native platform targets to prepare AroundU for production store release and cross-platform testing (Android, iOS, and Web) without requiring a custom purchased domain.

---

## Executive Summary

Earlier documentation in this repository referenced a legacy Firebase/Firestore architecture. AroundU now runs on **Supabase** and **Cloudflare R2** (`pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev`). A full security audit was performed against the live codebase, SQL schemas, Deno Edge Functions, client repositories, and platform manifests.

| Severity | Finding | Layer | Status |
| :--- | :--- | :--- | :--- |
| **CRITICAL** | `protect_user_sensitive_columns()` trigger ran `BEFORE UPDATE` only, allowing `INSERT` privilege escalation (`is_admin`, `is_banned`, `is_deleted`, `is_email_verified`, `likes_count`) after direct row deletion | Database SQL | **Fixed** (`BEFORE INSERT OR UPDATE`) |
| **CRITICAL** | `validate_direct_message_write()` and `validate_room_message_write()` ran `BEFORE INSERT` only, allowing arbitrary `media_url` / `type` / oversized `text` injection via `UPDATE` | Database SQL | **Fixed** (`BEFORE INSERT OR UPDATE` + duration check) |
| **HIGH** | `protect_match_immutable_fields()` permitted modifying `matches.last_message` text/type/created_at while preserving peer `sender_id` | Database SQL | **Fixed** (only `is_read` transition allowed for peer messages) |
| **HIGH** | `connection_requests` lacked a `BEFORE INSERT OR UPDATE` validation trigger for direct PostgREST writes (`intro_message` length & status) | Database SQL | **Fixed** (`validate_connection_request_write`) |
| **HIGH** | Dangerous superseded hotfix SQL scripts (`fix_accept_request.sql`, `fix_delete_account.sql`, `fix_postgis_and_extensions.sql`, `fix_profile_cleanup_triggers.sql`, `fix_proximity_room_owner_range_trigger.sql`) could overwrite hardened RPCs or drop PostGIS | Database SQL | **Removed** (consolidated in `supabase_schema.sql` & `fix_schema_and_security.sql`) |
| **HIGH** | `AdminRepository` swallowed non-404 Edge Function failures and fell back to direct table writes, bypassing Auth session revocation and audit logs; `admin-moderation` rejected `'resolved_banned'` | Edge Function & Client | **Fixed** |
| **HIGH** | `getUserImageProvider` & `getUserImageWidget` loaded arbitrary `https://` URLs and fell back to `CachedNetworkImage` for unknown schemes; `StorageService.uploadImage` and `UserRepository.uploadProfilePicture` accepted `http://` & external URLs verbatim | Client UI & Services | **Fixed** |
| **HIGH** | Unowned domain references could accidentally grant trust to an unpurchased third-party domain (`aroundu.app`) in CORS, App Links, or CSP | Config & Edge Functions | **Fixed** (removed unowned domain trust; uses `r2.dev` + `aroundu://` + `ALLOWED_ORIGINS` gate) |
| **MEDIUM** | Edge Functions (`r2-presign`, `admin-moderation`) previously allowed `localhost` even when `ALLOWED_ORIGINS` was configured; `r2-presign` rate-limiting failed open on DB errors and didn't validate malformed JSON as HTTP 400 | Edge Functions | **Fixed** |
| **MEDIUM** | `admin-moderation` did not check `{ error }` returned by `auth.admin.updateUserById(...)` when banning/unbanning at the Auth layer | Edge Functions | **Fixed** |
| **MEDIUM** | Release builds emitted unguarded `debugPrint()` logs containing error details, stack traces, and user IDs | Client | **Fixed** (`appLog` gated by `kDebugMode`) |
| **MEDIUM** | Account deletion wiped likes/requests before `deleteCurrentUser()` completed; legacy `InboxScreen` attempted cross-sender `matches.last_message` updates; unmapped `AuthRepository` errors exposed raw backend messages | Client | **Fixed** |
| **MEDIUM** | `cors.json` previously allowed `POST`/`DELETE` & `Authorization` headers; Web CSP lacked `object-src 'none'`, `base-uri 'self'`, `form-action 'self'`, and `referrer` policy | Web & CORS | **Fixed** |
| **HIGH (Publishing)** | iOS lacked `Runner.entitlements` (`com.apple.developer.applesignin`) and `ITSAppUsesNonExemptEncryption`; Android lacked `dataExtractionRules` (`API 31+`) and release keystore missing-file guards; Legal screens lacked UGC moderation, deletion, and ~150m grid location disclosures | Android / iOS / Legal | **Fixed** |

---

## Verified Defense-in-Depth Architecture

1. **Row Level Security & Database Invariants (`supabase_schema.sql`, `fix_schema_and_security.sql`, `supabase_scalability_and_cost_optimization.sql`)**
   - RLS enabled across all public tables (`users`, `blocks`, `likes`, `connection_requests`, `matches`, `messages`, `proximity_rooms`, `proximity_room_messages`, `reports`, `admin_audit_logs`, `security_rate_limits`, `auth_lookup_rate_limits`).
   - Sensitive columns on `public.users` (`is_admin`, `is_banned`, `is_deleted`, `is_email_verified`, `likes_count`) are protected on both `INSERT` and `UPDATE`.
   - Coordinates written to `users` and `proximity_rooms` are quantized to a ~150m grid (`fuzz_geography_point`) both on the client (`DiscoveryRepository.fuzzCoordinates`) and enforced in DB triggers.
   - Public profile discovery uses `SECURITY DEFINER` RPCs (`get_nearby_users`, `get_profiles_summary`) excluding `email`, exact GPS coordinates, banned/deleted users, Ghost Mode profiles, and blocked relationships.

2. **Serverless Edge Functions (`supabase/functions/`)**
   - `r2-presign`: Authenticates caller JWT via `supabase.auth.getUser(token)`, blocks banned/deleted callers, enforces DB-backed per-user rate limits (`consume_rate_limit`, fail-closed on DB errors), enforces folder/UID key ownership (`profiles/<uid>/...`, `posts/<uid>/...`, `chats/<uid>/...`), MIME/extension consistency, and 10 MB upload caps.
   - `admin-moderation`: Verifies JWT + `is_admin_user()` RPC, prevents self-ban, updates Postgres + Supabase Auth ban/global session revocation, and logs actions into `admin_audit_logs`.
   - When `ALLOWED_ORIGINS` is configured, only explicit listed origins are allowed (unless `ALLOW_LOCALHOST_CORS=true` is set for local dev). While `ALLOWED_ORIGINS` is unset (pre-domain phase), only `localhost`/`127.0.0.1` origins are allowed cleanly without trusting any unowned third-party domain.

3. **Client Input & Media Validation (`lib/core/`)**
   - Strictly validates network media URLs (`isSafeNetworkMediaUrl`), raster-only data URLs (`isSafeRasterDataUrl`), PostgREST filter identifiers (`sanitizePostgrestId`), email deliverability (`EmailValidator`), and password complexity.
   - All release diagnostics suppressed via `appLog()` (`kDebugMode`-gated).

4. **Remaining Pre-Submission Store Actions (Manual Console Steps)**
   See [DEPLOYMENT_GUIDE.md](file:///c:/Users/admin/StudioProjects/AroundU/DEPLOYMENT_GUIDE.md) for Supabase SQL/Edge Function deployment, R2 CORS policy application (`cors.json`), Google Play Background Location & Data Safety declarations, Apple Developer Portal Sign in with Apple setup, and optional custom-domain migration steps once you purchase a domain.
