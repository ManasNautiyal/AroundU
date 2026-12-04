# AroundU – Secret & Credential Leak Scan Report (`AROUNDU_SECRET_SCAN.md`)

**Assessment Date:** 2026-12-04  
**Scope:** Local workspace configs, `.env` files, Dart source, SQL scripts, Edge Functions, Android/iOS/Web build configurations, `build/web/main.dart.js`, `build/app/outputs/apk/release/app-release.apk`, and full Git commit history (`git rev-list --all`).  
**Masking Policy:** All credentials, passwords, keys, and tokens are masked (e.g., `a42f...****`). Public client identifiers (URLs, OAuth client IDs) are explicitly distinguished from confidential secrets.

---

## 1. Executive Summary

| Finding ID | Location | Credential / Identifier Type | Classification | Git Tracked? | Risk Level | Status |
|---|---|---|---|---|---|---|
| SEC-S01 | `functions/.env` (untracked local file) | `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` | **Confidential Secrets** | No (`.gitignore:42`) | **MEDIUM** | Confirmed |
| SEC-S02 | `android/key.properties` & `android/app/upload-keystore.jks` | Release keystore `storePassword`, `keyPassword`, `keyAlias`, JKS binary | **Signing Credentials** | No (`.gitignore:41,49-50`) | **MEDIUM** | Confirmed |
| SEC-S03 | Git history commits `a7a96949`..`f8d001b2` | Legacy Firebase config files (`google-services.json`, `GoogleService-Info.plist`, `firebase_options.dart`) with Google/Firebase API keys | **API Keys / Config Metadata** | Historical Git objects | **MEDIUM** | Confirmed |
| SEC-S04 | Git commit `d3e708ab` diff (`DEPLOYMENT_GUIDE.md`) | Legacy Firebase Admin SDK service account principal name | **Internal Service Account Email** | Historical Git object | **LOW** | Confirmed |
| SEC-S05 | `codemagic.yaml:33`, `test/security_hardening_test.dart:134` | Developer / test email addresses | **PII / Contact Metadata** | Yes | **LOW** | Confirmed |
| SEC-S06 | `lib/core/config/supabase_config.dart:6-26`, `web/index.html:13`, `build/web/main.dart.js`, `app-release.apk` (`libapp.so`) | Supabase URL, Supabase Publishable Key (`sb_p...****`), Google Web OAuth Client ID | **Intended Public Client Config** | Yes / Compiled | **INFO** | Confirmed |

**Clean Scan Confirmations (Not Found in Repo or Client Binaries):**
- No Supabase `service_role` JWT (`eyJ...`) or `sb_secret_...` key was found in `lib/`, `web/`, `android/`, `ios/`, `build/web/main.dart.js`, or `build/app/outputs/apk/release/app-release.apk` (`libapp.so` across `arm64-v8a`, `armeabi-v7a`, `x86_64`).
- No `R2_SECRET_ACCESS_KEY` or `R2_ACCESS_KEY_ID` was found inside Flutter source (`lib/`), compiled Web JS (`build/web/main.dart.js`), or compiled Android APK (`app-release.apk`).
- No hardcoded admin emails or hardcoded admin credentials remain in `supabase_schema.sql` (`supabase_schema.sql:236-237` uses SQL DB flags instead) or `lib/`.
- All unit/widget test files in `test/` use mock HTTP clients and dummy/synthetic test tokens rather than production credentials.

---

## 2. Detailed Credential & Exposure Findings

### SEC-S01 — Plaintext Cloudflare R2 Admin Credentials in Local `functions/.env`
- **File & Line:** `functions/.env` (untracked, ignored by `.gitignore:42`)
- **Masked Values:**
  - `R2_ACCOUNT_ID=7596...****` (length: 32)
  - `R2_ACCESS_KEY_ID=2559...****` (length: 32)
  - `R2_SECRET_ACCESS_KEY=a42f...****` (length: 64)
  - `R2_BUCKET_NAME=aroundu-media` (non-secret identifier)
  - `R2_PUBLIC_DOMAIN=pub-3d6a6c8bdb6345febf47a6a91c927962.r2.dev` (public bucket hostname)
- **Intended Public or Confidential:** **Confidential Secret.** `R2_ACCESS_KEY_ID` + `R2_SECRET_ACCESS_KEY` authenticate S3 API calls (`PUT`, `GET`, `LIST`, `DELETE`) against the `aroundu-media` bucket.
- **Realistic Exploitability:** Not directly reachable from remote clients because `functions/.env` is excluded by `.gitignore:42` and excluded from Flutter/Android/Web builds. However, plaintext storage inside the active codebase directory creates exposure risk via workstation backup sync, accidental zip/archive sharing, developer malware, or legacy Firebase Functions deployment (`functions/index.js`).
- **Potential Consequences:** Full read, overwrite, listing, and deletion of all media across `profiles/`, `posts/`, and `chats/` in Cloudflare R2.
- **Recommended Remediation:**
  1. Keep active R2 keys exclusively in Supabase Edge Function Secrets (`supabase secrets set`).
  2. Delete local `functions/.env` (and retire/archive legacy `functions/` directory if Firebase is decommissioned) or store secrets in an OS password manager/secret vault rather than plaintext files inside the repo tree.
  3. Rotate `R2_ACCESS_KEY_ID` / `R2_SECRET_ACCESS_KEY` in Cloudflare Dashboard if `functions/.env` was ever shared or synced externally.

---

### SEC-S02 — Plaintext Android Release Keystore Passwords in `android/key.properties`
- **File & Line:** `android/key.properties` and `android/app/upload-keystore.jks` (ignored by `.gitignore:41,49-50`)
- **Masked Values:**
  - `storePassword=arou...****` (length: 33)
  - `keyPassword=arou...****` (length: 33)
  - `keyAlias=******`
  - `storeFile=upload-keystore.jks`
- **Intended Public or Confidential:** **Confidential Signing Secret.**
- **Realistic Exploitability:** Low remotely while kept untracked/offline; high impact if the developer machine, local backup, or zip snapshot is compromised or pushed accidentally (`git add -f`).
- **Potential Consequences:** Anyone obtaining `upload-keystore.jks` and `android/key.properties` can sign rogue Android updates or impersonate the app identity if Google Play App Signing upload key compromise occurs.
- **Recommended Remediation:**
  1. Move `upload-keystore.jks` and signing credentials outside the source tree into CI/CD encrypted secrets (e.g., Codemagic / GitHub Actions secret store) and password manager backup, referencing via environment variables during local release builds instead of storing plaintext credentials inside `android/`.
  2. Ensure Google Play App Signing is active so a compromised upload key can be reset through Google Play Console without losing the app signing key.

---

### SEC-S03 — Legacy Firebase API Keys & Configuration Retained in Git History
- **Location:** Git commits `a7a96949` through `f8d001b2` (files subsequently deleted in later commits, including `android/app/google-services.json`, `ios/Runner/GoogleService-Info.plist`, and `lib/firebase_options.dart`).
- **Masked Values:** Google/Firebase client API keys matching `AIza...****` (length: 39).
- **Intended Public or Confidential:** Firebase client API keys identify the Google Cloud / Firebase project and are semi-public in client apps, **but** become exploitable if Firebase Auth, Cloud Firestore, Storage rules, or unrestricted GCP APIs remain active on project `aroundu-f57a3`.
- **Realistic Exploitability:** Anyone cloning or fetching full Git history (`git log -p`) recovers these project identifiers and API keys. If `aroundu-f57a3` GCP project still has unrestricted APIs enabled (e.g., Maps/Places/FCM/Identity Toolkit) or legacy `functions/index.js` deployed, attackers can abuse quota or probe legacy Firebase endpoints.
- **Recommended Remediation:**
  1. If the legacy Firebase project (`aroundu-f57a3`) is decommissioned, shut down or restrict the API keys in Google Cloud Console (Credentials -> API & Application restrictions).
  2. If publishing the Git repository or sharing history, scrub historical blobs using `git filter-repo` (e.g., `--invert-paths` for `google-services.json`, `GoogleService-Info.plist`, `firebase_options.dart`) and force-push / rotate affected keys.

---

### SEC-S04 — Historical Reference to Firebase Admin SDK Service Account Email
- **Location:** Git commit `d3e708ab` diff on `DEPLOYMENT_GUIDE.md`
- **Exposed Value:** `firebase-adminsdk-fbsvc@aroundu-f57a3.iam.gserviceaccount.com`
- **Intended Public or Confidential:** Internal service principal identifier (non-secret email, no private key JSON committed; `firebase-key.json` is listed in `.gitignore:51`).
- **Potential Consequences:** Minor reconnaissance information revealing the legacy GCP project ID (`aroundu-f57a3`).
- **Recommended Remediation:** Keep service account JSON key files out of disk/git; optionally purge historical references when cleaning Git history.

---

### SEC-S05 — Developer / Test Email Exposure in CI & Test Files
- **Locations:**
  - `codemagic.yaml:33` (`manasnautiyal12@gmail.com` in build notification `recipients`)
  - `test/security_hardening_test.dart:134` (`manasnautiyal2@gmail.com` used in unit test case)
- **Intended Public or Confidential:** Non-secret personal/developer email metadata.
- **Potential Consequences:** Targeted phishing/social engineering against the maintainer account if the repository becomes public.
- **Recommended Remediation:** Use a role/CI distribution email or Codemagic team notification setting instead of personal Gmail addresses in committed CI config, and use synthetic `example.com` / test fixtures in tests where possible.

---

### SEC-S06 — Client-Embedded Supabase & OAuth Identifiers (Public-by-Design)
- **Locations:**
  - `lib/core/config/supabase_config.dart:6-26`:
    - `supabaseUrl`: `https://lmbilqgougwqazkdsxaq.supabase.co`
    - `supabaseAnonKey`: `sb_p...****` (length: 46; publishable anon key)
    - `googleClientId`: `243543134711-fmdoujf792lj63nld2af2k210v3ltmuo.apps.googleusercontent.com`
  - `web/index.html:13`: Google Sign-In client ID meta tag (`243543134711-...`)
  - `build/web/main.dart.js` & `build/app/outputs/apk/release/app-release.apk` (`lib/arm64-v8a|armeabi-v7a|x86_64/libapp.so`): Compiled bundles contain the same `supabaseUrl`, `sb_p...****` publishable key, and `googleClientId`.
- **Intended Public or Confidential:** **Intended to be public** in browser/mobile client bundles.
- **Realistic Exploitability:** Because anyone can extract `https://lmbilqgougwqazkdsxaq.supabase.co` and `sb_p...****` from the APK or web JS, attackers do not need the Flutter UI — they can talk directly to PostgREST (`/rest/v1/*`), RPC (`/rest/v1/rpc/*`), Auth (`/auth/v1/*`), and Realtime (`/realtime/v1/*`). Therefore, security depends **100%** on database RLS, trigger guards, RPC authorization, and Auth settings (see `AROUNDU_RLS_AUDIT.md` and `AROUNDU_API_AUDIT.md`).
- **Recommended Remediation:** Continue injecting environment overrides via `--dart-define` during release builds, never bundle `service_role` or `sb_secret_*` keys into client builds, and resolve all RLS/RPC bypasses identified in this audit.

---

## 3. Dependency, IDE & Build Artifact Checks

| Artifact / File Checked | Finding | Notes |
|---|---|---|
| `android/app/build.gradle.kts` | Safe | `isMinifyEnabled = true`, `isShrinkResources = true`, no hardcoded keystore password; fails release build if `key.properties` missing. |
| `android/app/src/main/res/xml/network_security_config.xml` | Safe | `cleartextTrafficPermitted="false"`. |
| `android/app/src/main/res/xml/data_extraction_rules.xml` & `AndroidManifest.xml:14` | Safe | `allowBackup="false"`, `fullBackupContent="false"`. |
| `build/app/outputs/apk/release/app-release.apk` | Verified | Contains only public `sb_p...****`, Supabase URL, `r2.dev` public domain, Google Client ID. Zero `R2_SECRET_ACCESS_KEY` or `service_role`. |
| `build/web/main.dart.js` | Verified | Same public values only; no service secrets. |
| `android/.kotlin/errors/*.log`, `aroundu.iml`, `android/aroundu_android.iml` | Clean | No keys, passwords, or tokens found. |
| `supabase/functions/.env` / `.env` / `.env.local` | Not present | Checked workspace; only `functions/.env`, `functions/.env.example`, and `android/key.properties` exist locally. |
