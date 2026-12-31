# Fix: Last item of a list hides under the phone's bottom bar

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/safe-area-replacement
- **Needs new dependency**: none

## Why

On phones with a gesture bar or three-button bar, the last row of AroundU's lists and forms can sit under the system bar. A fixed number like 16 or 24 is not enough on every phone, and wrapping a list in `SafeArea` clips items as they scroll. Add bottom space equal to the bar's real height at the end of each scrollable.

## Where

No `viewPaddingOf` or dynamic bottom padding exists in the app today. Every vertical scrollable below ends without space for the bottom system bar. Line numbers are from the current code.

Pages and sheets with a `SingleChildScrollView`:

| Location | Current padding / child |
| --- | --- |
| `lib/features/admin/presentation/screens/admin_portal_screen.dart:222` | `padding: const EdgeInsets.all(24),` |
| `lib/features/auth/presentation/screens/email_verification_screen.dart:287` | `padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 20.0),` |
| `lib/features/auth/presentation/screens/login_screen.dart:290` | `padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),` |
| `lib/features/auth/presentation/screens/login_screen.dart:896` | no padding |
| `lib/features/auth/presentation/screens/reset_password_screen.dart:97` | `padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),` |
| `lib/features/chat/presentation/screens/chat_screen.dart:1953` | `padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),` |
| `lib/features/chat/presentation/widgets/chat_common_widgets.dart:373` | `padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),` |
| `lib/features/chat/presentation/widgets/create_room_sheet.dart:224` | no padding |
| `lib/features/connections/presentation/widgets/connection_intro_sheet.dart:42` | `padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),` |
| `lib/features/connections/presentation/widgets/match_overlay.dart:92` | no padding (check its `padding:` line just below) |
| `lib/features/discovery/presentation/widgets/profile_detail_sheet.dart:347` | `ListView` — see below |
| `lib/features/discovery/presentation/widgets/profile_panels.dart:504` | no padding |
| `lib/features/onboarding/presentation/screens/location_permission_screen.dart:261` | no padding |
| `lib/features/onboarding/presentation/screens/profile_setup_screen.dart:379` | `padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 24.0),` |
| `lib/features/onboarding/presentation/screens/profile_setup_screen.dart:510` | `padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),` |
| `lib/features/onboarding/presentation/screens/profile_setup_screen.dart:645` | `padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),` |
| `lib/features/safety/presentation/widgets/user_moderation_dialogs.dart:116` | no padding |
| `lib/features/settings/presentation/screens/edit_profile_screen.dart:423` | `padding: const EdgeInsets.all(24.0),` |
| `lib/features/settings/presentation/screens/legal_screens.dart:34` | `padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 32.0),` |
| `lib/features/settings/presentation/screens/legal_screens.dart:101` | `padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 32.0),` |
| `lib/features/settings/presentation/screens/settings_screen.dart:107` | `padding: const EdgeInsets.all(20),` |
| `lib/features/settings/presentation/screens/settings_screen.dart:167` | no padding |
| `lib/features/settings/presentation/screens/settings_screen.dart:238` | `EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 56, ...)` |
| `lib/features/settings/presentation/screens/settings_screen.dart:919` | no padding (delete-account dialog Column) |

Pages and sheets with a `ListView`:

| Location | Current padding |
| --- | --- |
| `lib/features/admin/presentation/screens/admin_portal_screen.dart:483` | `EdgeInsets.symmetric(horizontal: 16, vertical: 8)` |
| `lib/features/admin/presentation/screens/admin_portal_screen.dart:789` | `EdgeInsets.fromLTRB(16, 4, 16, 20)` |
| `lib/features/admin/presentation/screens/admin_portal_screen.dart:1464` | `EdgeInsets.all(16)` |
| `lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart:191` | `EdgeInsets.only(bottom: showModerationBar ? 104 : 32)` |
| `lib/features/chat/presentation/screens/chat_rooms_screen.dart:423` | `EdgeInsets.symmetric(horizontal: isDesktop ? 12 : 16, vertical: 12)` |
| `lib/features/connections/presentation/screens/inbox_screen.dart:824` | `EdgeInsets.symmetric(horizontal: 12, vertical: 10)` |
| `lib/features/connections/presentation/screens/inbox_screen.dart:877` | `EdgeInsets.symmetric(horizontal: 16, vertical: 10)` |
| `lib/features/connections/presentation/screens/inbox_screen.dart:967` | `EdgeInsets.symmetric(horizontal: 16, vertical: 10)` |
| `lib/features/connections/presentation/screens/inbox_screen.dart:996` | `EdgeInsets.symmetric(horizontal: 16, vertical: 10)` |
| `lib/features/connections/presentation/screens/inbox_screen.dart:1053` | `EdgeInsets.symmetric(horizontal: 16, vertical: 10)` |
| `lib/features/connections/presentation/screens/inbox_screen.dart:1083` | `EdgeInsets.symmetric(horizontal: 16, vertical: 10)` |
| `lib/features/discovery/presentation/widgets/profile_detail_sheet.dart:347` | check its `padding:` below the `ListView(` |
| `lib/features/safety/presentation/screens/blocked_users_screen.dart:62` | `EdgeInsets.symmetric(horizontal: 16, vertical: 12)` |

Do **not** change the two chat message lists (`chat_screen.dart:1049`, `local_room_screen.dart:637`): they sit above the composer, not at the screen bottom.

## The fix

Add the catalog's `BottomPadding` widget. Then give every scrollable above a bottom padding from it: `BottomPadding.of(context, minimum: <current bottom inset, or 16>)`.

```dart
// lib/core/widgets/bottom_padding.dart — new file
import 'package:flutter/widgets.dart';

class BottomPadding extends StatelessWidget {
  const BottomPadding({super.key});

  static double of(BuildContext context, {double minimum = 16}) {
    final double viewPadding = MediaQuery.viewPaddingOf(context).bottom;
    return viewPadding > minimum ? viewPadding : minimum;
  }

  @override
  Widget build(BuildContext context) {
    final double height = of(context);
    return SizedBox(height: height);
  }
}
```

Use it like this:

```dart
// ListView: replace the bottom of its padding
ListView.separated(
  padding: EdgeInsets.only(
    left: 16,
    right: 16,
    top: 10,
    bottom: BottomPadding.of(context, minimum: 10),
  ),
  ...
)

// SingleChildScrollView: fold the bottom into its existing padding
SingleChildScrollView(
  padding: EdgeInsets.all(24).copyWith(
    bottom: BottomPadding.of(context, minimum: 24),
  ),
  ...
)
```

## Steps

1. Create `lib/core/widgets/bottom_padding.dart` with the code above.
2. Import it (`import '.../core/widgets/bottom_padding.dart';` — relative path from each file) in every file listed in "Where" that you edit.
3. For every `SingleChildScrollView` row in the first table:
   - If it has a fixed `padding:`, keep left/right/top as they are and set `bottom: BottomPadding.of(context, minimum: <its current bottom value, else 16>)` (for `EdgeInsets.all(x)` use `.copyWith(bottom: BottomPadding.of(context, minimum: x))`).
   - If it has no padding, add `padding: EdgeInsets.only(bottom: BottomPadding.of(context, minimum: 16)),`.
4. For every `ListView` row in the second table: keep its left/right/top padding and set the bottom to `BottomPadding.of(context, minimum: <its current bottom value, else 16>)`. For `admin_user_profile_sheet.dart:191` use:
   `padding: EdgeInsets.only(bottom: (showModerationBar ? 104 : 32) + BottomPadding.of(context, minimum: 0))`.
5. Do not add `BottomPadding()` as a `Column` child where the scrollable already has a `padding:` — one bottom space only.

## Check it

`flutter analyze lib/core/widgets/bottom_padding.dart lib/features/admin/presentation/screens/admin_portal_screen.dart lib/features/connections/presentation/screens/inbox_screen.dart lib/features/settings/presentation/screens/settings_screen.dart lib/features/onboarding/presentation/screens/profile_setup_screen.dart lib/features/auth/presentation/screens/login_screen.dart` exits clean.
`grep -c "BottomPadding.of(context" lib/features/connections/presentation/screens/inbox_screen.dart` → 6.
`grep -c "BottomPadding.of(context" lib/features/settings/presentation/screens/settings_screen.dart` → 4.
`grep -c "BottomPadding.of(context" lib/features/onboarding/presentation/screens/profile_setup_screen.dart` → 3.
`grep -c "BottomPadding.of(context" lib/features/auth/presentation/screens/login_screen.dart` → 2.
`grep -c "BottomPadding.of(context" lib/features/admin/presentation/screens/admin_portal_screen.dart` → 4.

## Don't touch

- Chat message lists (`chat_screen.dart:1049`, `local_room_screen.dart:637`) — not at the screen bottom.
- `shrinkWrap` GridViews (`admin_portal_screen.dart:249`, `admin_user_profile_sheet.dart:856`) — they do not scroll themselves.
- The horizontal filter bar (`admin_portal_screen.dart:830`) — not vertical.
- No SafeArea changes on scrollables. No new dependencies.

## STOP if

- The code at any location in "Where" doesn't match the quoted excerpt (line numbers may move; match by code).
- A scrollable you edit has no enclosing context with `MediaQuery` (e.g. a plain widget test harness).
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
