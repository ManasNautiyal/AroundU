# AroundU

AroundU is a privacy-first, location-aware social discovery and messaging app built with **Flutter**, **Supabase** (Postgres, PostGIS, Auth, Realtime, Storage, Deno Edge Functions), and **Cloudflare R2**.

## Key Features
- **Privacy-First Proximity Radar:** Quantizes coordinates to an approximate ~150 m grid (`DiscoveryRepository.fuzzCoordinates` and Postgres triggers) before storing or computing distances.
- **Ghost Mode & Safety Controls:** Instant visibility toggle, two-way user blocking (`block_user_safe`), and user reporting moderated via the `admin-moderation` Edge Function.
- **Direct Chat & Local Proximity Rooms:** Cursor-paginated direct chats and location-scoped proximity rooms that stay active for 48 hours or until the creator deletes them.
- **Media Delivery:** All media, including profile pictures, uploads to Cloudflare R2 through presigned URLs (`r2-presign` Edge Function). Legacy Supabase Storage reads and cleanup stay for old URLs.
- **Account & Data Deletion:** Atomic account and media deletion (`delete_user_account` RPC + `r2-presign` cleanup) accessible in Settings.

## Development & Verification
```bash
flutter pub get
flutter analyze
flutter test
```

See [DEPLOYMENT_GUIDE.md](DEPLOYMENT_GUIDE.md) for production configuration and store publishing instructions.
