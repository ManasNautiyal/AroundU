# AroundU Production Deployment & Store Publishing Guide

**Stack:** Flutter (Android, iOS, Web) · Supabase (Postgres + PostGIS + Auth + Realtime + Storage + Deno Edge Functions) · Cloudflare R2 (`r2.dev` / custom domain)

> **Note:** Never commit `.env`, `android/key.properties`, `android/app/upload-keystore.jks`, or `firebase-key.json` to version control.

---

## 1. Supabase Database Setup & Security Migrations

Run **`supabase_schema.sql`** in **Supabase Dashboard -> SQL Editor** for both fresh projects and upgrades to existing projects (it is fully idempotent and remains the canonical full schema including `private.*` helpers, `consume_user_rate_limit`, chat soft-delete/purge RPCs, and retention tables).

Verify after running:
- All tables under `public` have RLS enabled (`ALTER TABLE ... ENABLE ROW LEVEL SECURITY`).
- Triggers `trg_protect_user_sensitive_columns`, `trg_validate_direct_message_write`, `trg_validate_room_message_write`, `trg_validate_connection_request_write`, `trg_protect_match_immutable_fields`, and `trg_fuzz_*` are active.
- PostGIS resides inside the `extensions` schema.
- Enable `pg_cron` and `pg_net` in **Dashboard -> Database -> Extensions**. The schema then creates two jobs every 6 hours: `aroundu-cleanup-stale-ephemeral-data` (DB pruning) and `aroundu-cleanup-r2-room-media` (R2 room media cleanup; see section 3.3).

---

## 2. Supabase Auth & Email Configuration

1. Configure **Site URL** in **Authentication -> URL Configuration** to your hosted web URL (or `http://localhost:3000` while testing locally before hosting Web).
2. Add **Redirect URLs**:
   - `aroundu://login-callback` (default mobile OAuth / deep-link callback)
   - `http://localhost:*` (for local `flutter run -d chrome` testing; remove before production Web launch)
   - Your deployed HTTPS Web origin (if publishing Web)
3. Enable providers:
   - **Email/Password** (with **Confirm email** enabled).
   - **Google OAuth** (Web + Android SHA-1/SHA-256 + iOS Client ID).
   - **Apple Sign-In** (Services ID / Bundle ID `com.aroundu.aroundu`).
4. Configure custom SMTP to avoid Supabase built-in email rate limits.

---

## 3. Cloudflare R2 Bucket & Supabase Edge Functions

### 3.1 R2 CORS Configuration (`cors.json`)
Your bucket uses the public `*.r2.dev` URL (`pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev`). Apply **`cors.json`** in **Cloudflare Dashboard -> R2 -> Bucket Settings -> CORS Policy**:
- `AllowedOrigins` is now explicit and does **not** use `*`: `http://localhost:3000`, `http://127.0.0.1:3000`, and the placeholder `https://your-web-domain.example`. `AllowedMethods` is `GET`, `HEAD`, `PUT`; `AllowedHeaders` is `Content-Type`, `Cache-Control`.
- **Before you host the Web app:** replace `https://your-web-domain.example` in **`cors.json`** and in your R2 CORS policy with your exact live Web origin (for example `https://aroundu.example.com`). Origins match exactly: scheme, host and port. R2 does not allow a port wildcard, so add each localhost port separately if you use another port.
- Local Web development: run Flutter on port 3000 (`flutter run -d chrome --web-port 3000`) so it matches `cors.json`.
- Why `PUT` is protected: every `PUT` needs a short-lived (300 s) AWS SigV4 presigned URL issued only by `r2-presign` after JWT verification, rate-limiting, folder/UID ownership checks, MIME/extension checks, and 10 MB size capping. Browser CORS does not allow `DELETE` or `POST`.

### 3.2 Deploy Edge Functions & Set Secrets
```bash
supabase secrets set \
  R2_ACCOUNT_ID="<cloudflare_account_id>" \
  R2_ACCESS_KEY_ID="<r2_access_key_id>" \
  R2_SECRET_ACCESS_KEY="<r2_secret_access_key>" \
  R2_BUCKET_NAME="aroundu-media" \
  R2_PUBLIC_DOMAIN="pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev" \
  CRON_SECRET="<long-random-secret>"

supabase functions deploy r2-presign
supabase functions deploy admin-moderation
```
- `CRON_SECRET` protects the scheduled `cleanup_expired_room_media` action. Use a long random value and store the same value in Supabase Vault (see section 3.3).
- While `ALLOWED_ORIGINS` is unset (pre-domain / local Web testing mode), `r2-presign` and `admin-moderation` automatically allow `http://localhost:*` / `http://127.0.0.1:*` origins without trusting any unowned third-party domain.
- **Once you publish Web to a live domain/origin:**
  ```bash
  supabase secrets set ALLOWED_ORIGINS="https://your-hosted-web-origin"
  ```
  (Add `ALLOW_LOCALHOST_CORS=true` only temporarily if local browser debugging is still needed.)

### 3.3 Schedule R2 Cleanup & Apply Lifecycle
1. In **Supabase Dashboard -> Database -> Extensions**, enable `pg_cron` and `pg_net`.
2. Run **`supabase/migrations/20261226000000_schedule_r2_cleanup.sql`** in **SQL Editor** (or re-run `supabase_schema.sql`). It creates the idempotent `aroundu-cleanup-r2-room-media` job and `private.invoke_r2_cleanup()`.
3. Store the same `CRON_SECRET` value in Supabase Vault:
   ```sql
   SELECT vault.create_secret('<same long-random-secret>', 'r2_cleanup_cron_secret');
   ```
   To change an existing secret, update `vault.secrets` with `vault.update_secret` or delete and recreate it. Optional: add `r2_cleanup_function_url` in Vault if your function URL is not the project default.
4. Apply **`r2-lifecycle.json`** to the `aroundu-media` bucket so orphaned `rooms/` objects expire after 90 days and incomplete multipart uploads abort after 1 day. Room media in `rooms/` expires after 90 days if cleanup misses it. Direct-message media in `chats/` never auto-expires:
   ```bash
   npx wrangler r2 bucket lifecycle set aroundu-media --file r2-lifecycle.json
   ```
   This replaces the full lifecycle configuration. Add any existing rules you want to keep. You can also add the rules in **Cloudflare Dashboard -> R2 -> aroundu-media -> Settings -> Object Lifecycle Rules**.
5. Check the job:
   ```sql
   SELECT jobname, schedule, command FROM cron.job
   WHERE jobname IN ('aroundu-cleanup-stale-ephemeral-data', 'aroundu-cleanup-r2-room-media');
   ```
   The R2 job runs at minute 43 every 6 hours. It calls `r2-presign` with action `cleanup_expired_room_media`, deletes R2 room media from expired rooms, then deletes those room rows. The DB job at minute 17 only prunes rate limits and old connection requests, so it never deletes a room before its R2 media is removed.

---

## 4. Dart Defines for Production Builds

Mobile and Web builds work out of the box with the `r2.dev` public URL (`pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev`) and `aroundu://login-callback` redirect. Override per environment using `--dart-define` if needed:

```bash
--dart-define=SUPABASE_URL=https://your-project.supabase.co \
--dart-define=SUPABASE_ANON_KEY=your_publishable_anon_key \
--dart-define=GOOGLE_CLIENT_ID=your_google_web_client_id \
--dart-define=AUTH_REDIRECT_URL=aroundu://login-callback \
--dart-define=R2_PUBLIC_DOMAIN=pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev
```

Never pass service-role keys, R2 secret keys, or admin tokens via `--dart-define` into client builds.

---

## 5. Android Publishing Checklist (Google Play)

1. **Signing (`android/key.properties`):**
   - Verified `android/key.properties` and `android/app/upload-keystore.jks` exist locally and remain gitignored.
   - `android/app/build.gradle.kts` enables `isMinifyEnabled = true`, `isShrinkResources = true`, and fails release builds if signing credentials are missing.
2. **Manifest & Backup Security:**
   - `android:allowBackup="false"`, `android:fullBackupContent="false"`, `android:dataExtractionRules="@xml/data_extraction_rules"`, and `android:networkSecurityConfig="@xml/network_security_config"` (`cleartextTrafficPermitted="false"`) are configured.
   - `aroundu://login-callback` is active for OAuth/deep-link PKCE callbacks; the verified HTTPS App Links block in `AndroidManifest.xml` stays commented out until you purchase a domain and host `/.well-known/assetlinks.json`.
3. **Build AAB:**
   ```bash
   flutter build appbundle --release
   ```
4. **Play Console Declarations Required Before Review:**
   - **Background Location Permission (`ACCESS_BACKGROUND_LOCATION` / `FOREGROUND_SERVICE_LOCATION`):** Provide the required justification & short screen-recording demo showing the prominent disclosure on `LocationPermissionScreen`.
   - **Data Safety & Account Deletion:** Reference the in-app **Settings > Delete Account** flow.
   - **User-Generated Content (UGC):** Note built-in **Block**, **Report**, and `admin-moderation` ban enforcement.

---

## 6. iOS Publishing Checklist (App Store Connect)

1. **Capabilities & Entitlements:**
   - `ios/Runner/Runner.entitlements` configures **Sign in with Apple** (`com.apple.developer.applesignin`) across Debug, Release, and Profile targets.
   - Enable **Sign in with Apple** for `com.aroundu.aroundu` in the Apple Developer Portal and regenerate provisioning profiles.
   - `aroundu://login-callback` is configured in `ios/Runner/Info.plist` (`CFBundleURLTypes`).
2. **Info.plist Compliance:**
   - `ITSAppUsesNonExemptEncryption` is set to `false` (using standard HTTPS/TLS only).
   - Location and media usage strings disclose the ~150 m grid approximation and 500 m radar radius.
3. **Build IPA (on macOS / Xcode / Codemagic):**
   ```bash
   flutter build ipa --release
   ```

---

## 7. Web Local Testing & Hosted Deployment

- **Local Testing (`flutter run -d chrome`):** Works out of the box against `r2.dev` (`web/index.html` allows localhost WebSockets/dev connections plus `https://*.r2.dev` and `https://*.cloudflarestorage.com`).
- **When Deploying Web to Production HTTPS Hosting** (Cloudflare Pages, Vercel, Firebase Hosting, etc.):
  1. Tighten `web/index.html` CSP for production hosting (remove `'unsafe-eval'` and localhost URLs once local testing is complete).
  2. Configure HTTP response headers on your host:
     ```text
     Strict-Transport-Security: max-age=31536000; includeSubDomains; preload
     X-Frame-Options: DENY
     Content-Security-Policy: frame-ancestors 'none'
     X-Content-Type-Options: nosniff
     Referrer-Policy: strict-origin-when-cross-origin
     Permissions-Policy: camera=(self), microphone=(), geolocation=(self)
     ```
  3. Update `cors.json` / R2 bucket CORS (replace `https://your-web-domain.example`) and `ALLOWED_ORIGINS` on Supabase Edge Functions to match your live Web origin.

---

## 8. Optional: Later Migration to a Custom Domain

Once you purchase a domain (e.g., `yourdomain.com` + `media.yourdomain.com`):
1. Update `R2_PUBLIC_DOMAIN` in Supabase Edge Function secrets, add `custom` regex in SQL `is_valid_media_url()`, and pass `--dart-define=R2_PUBLIC_DOMAIN=media.yourdomain.com` (and add it to `web/index.html` CSP).
2. Restrict `cors.json` and `ALLOWED_ORIGINS` strictly to your purchased domain(s).
3. Uncomment the `https://` App Links filter in `android/app/src/main/AndroidManifest.xml`, add `Associated Domains` to `ios/Runner/Runner.entitlements`, host `.well-known/assetlinks.json` and `apple-app-site-association`, and pass `--dart-define=AUTH_REDIRECT_URL=https://yourdomain.com/login-callback`.
4. Update the support email in `lib/features/settings/presentation/screens/legal_screens.dart` to an active domain support address.
