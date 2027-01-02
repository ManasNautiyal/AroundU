# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Users
People on phones and the web who want to meet others nearby in the moment. They open AroundU when they are at a cafe, campus, event, or new place and want to see who is around and start a low-pressure chat. Admin users moderate reports, rooms, and profiles.

## Product Purpose
AroundU is a privacy-first, location-aware social discovery and messaging app. People see nearby profiles on a radar, like them, send a short intro request, and chat one-to-one or in time-limited local proximity rooms. Success means people find someone nearby and start a conversation without exposing their exact location.

## Positioning
Approximate location (quantized to about a 150 m grid) plus explicit two-way consent before a chat opens. Users can go Undercover at any time to hide from the radar, and can block or report anyone.

## Operating Context
Used on the go on Android, iOS, and Flutter web/desktop. Sessions are short and interruptible; location permission and connectivity can drop at any time. Chats and rooms run in real time through Supabase.

## Capabilities and Constraints
- Flutter app with Forui and Material widgets, Riverpod state, Supabase backend (Postgres/PostGIS, Auth, Realtime, Storage), Cloudflare R2 for media.
- Features: nearby radar, profile deck, likes and sent likes, connection requests with an intro message, direct chats, proximity rooms (48-hour lifetime, one active room per creator), ghost/Undercover mode, blocking, reporting, admin portal, account deletion.
- Visual system is defined in code in `lib/core/theme/app_theme.dart` (obsidian zinc dark palette, Epilogue type, 11-step spacing scale). Light tokens exist in the same file.
- Platform: one Flutter codebase, adaptive layout (bottom nav on phones, sidebar on wide screens).

## Brand Commitments
- Name: AroundU. Voice: calm, direct, human, a little playful ("Undercover", "Say hello first").
- Dark obsidian surfaces with crisp hairline borders and restrained red accent for likes, matches, and destructive actions.

## Evidence on Hand
- Repository README, `docs/improvements/design/findings.md` and 24 UX fix plans in `docs/improvements/design/plans/`.
- Widget and unit tests in `test/`.

## Product Principles
1. Privacy is visible: the user always knows whether they are visible or Undercover.
2. Consent before conversation: no cold DMs, always an intro request.
3. Calm, low-clutter surfaces; the person nearby is the focus, not the chrome.
4. Never lose the user's place or work: inputs, scroll position, and state survive interruptions.

## Accessibility & Inclusion
- Target WCAG AA contrast (4.5:1 body, 3:1 large text) on both dark and light tokens.
- Touch targets 44–48 pt minimum; respect system text size within limits that keep layouts intact.
- Every interactive control needs an accessible label.
