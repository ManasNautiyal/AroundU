# Fix: Every browser tab says the same thing

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/browser-tab-title
- **Needs new dependency**: none

## Why

AroundU's web build uses one static title (`AroundU`, from `MaterialApp.title`), so browser tabs, history, and bookmarks all look alike. Each page should name itself, and the main tabs should change the title when you switch tabs.

## Where

No `Title(` widget exists in the app. `MaterialApp` sets only a static title in `lib/main.dart:165`:

```dart
// lib/main.dart:165 — current
      title: 'AroundU',
```

The main tab layout in `lib/features/connections/presentation/screens/main_layout.dart` has two build branches (desktop sidebar and mobile bottom bar), each returning `AppTheme.ensureForuiTheme(...)`. The active tab is `activeIndex` (desktop) and `mobileIndex` (mobile); the tab order is:

```dart
// lib/main.dart — not present; tab order comes from main_layout.dart:47
  final List<Widget> _baseTabs = const [
    RadarScreen(),                  // 0 Discover
    InboxScreen(selectedTabOverride: 0), // 1 Chats
    ChatRoomsScreen(),              // 2 Group Chats
    InboxScreen(selectedTabOverride: 1), // 3 Likes
    SettingsScreen(),               // 4 Profile
  ];
  // plus AdminPortalScreen() at index 5 when the user is an admin
```

Pushed screens with their own route (each has a single `return AppTheme.ensureForuiTheme(` root in its main build):

| File | Line | Title |
| --- | --- | --- |
| `lib/features/auth/presentation/screens/login_screen.dart` | 283 | Sign In |
| `lib/features/auth/presentation/screens/reset_password_screen.dart` | 85 | Reset Password |
| `lib/features/auth/presentation/screens/email_verification_screen.dart` | 269 | Verify Email |
| `lib/features/onboarding/presentation/screens/profile_setup_screen.dart` | 303 | Create Profile |
| `lib/features/onboarding/presentation/screens/location_permission_screen.dart` | 255 | Location |
| `lib/features/chat/presentation/screens/chat_screen.dart` | 758 | Chat |
| `lib/features/chat/presentation/screens/local_room_screen.dart` | 449 | Room |
| `lib/features/safety/presentation/screens/blocked_users_screen.dart` | 24 | Blocked Users |
| `lib/features/settings/presentation/screens/edit_profile_screen.dart` | 306 | Edit Profile |
| `lib/features/settings/presentation/screens/legal_screens.dart` | 10 | Terms of Service |
| `lib/features/settings/presentation/screens/legal_screens.dart` | 77 | Privacy Policy |

Tabs inside `MainLayout` (Discover, Chats, Group Chats, Likes, Profile, Admin) get their titles from `MainLayout`, not from the tab screens.

## The fix

Wrap each pushed screen's root in Flutter's `Title` widget. Wrap `MainLayout`'s two roots in a `Title` whose text follows the active tab. `Title.color` must be opaque; use `AppTheme.black` (`0xFF09090B`).

```dart
// target shape for a pushed screen, e.g. login_screen.dart build()
    return Title(
      title: 'Sign In · AroundU',
      color: AppTheme.black,
      child: AppTheme.ensureForuiTheme(
        context,
        ...unchanged existing content...
      ),
    );
```

```dart
// target in _MainLayoutState (lib/features/connections/presentation/screens/main_layout.dart)
  String _tabTitle(int index) {
    const List<String> titles = <String>[
      'Discover',
      'Chats',
      'Group Chats',
      'Likes',
      'Profile',
      'Admin',
    ];
    return index >= 0 && index < titles.length ? titles[index] : 'AroundU';
  }
```

Desktop branch:

```dart
      return Title(
        title: '${_tabTitle(activeIndex)} · AroundU',
        color: AppTheme.black,
        child: AppTheme.ensureForuiTheme(
          context,
          ...unchanged desktop content...
        ),
      );
```

Mobile branch:

```dart
    return Title(
      title: '${_tabTitle(mobileIndex)} · AroundU',
      color: AppTheme.black,
      child: AppTheme.ensureForuiTheme(
        context,
        ...unchanged mobile content...
      ),
    );
```

## Steps

1. In `lib/features/connections/presentation/screens/main_layout.dart`, add `_tabTitle` to `_MainLayoutState`. Wrap the desktop branch's `return AppTheme.ensureForuiTheme(` in `Title(title: '${_tabTitle(activeIndex)} · AroundU', color: AppTheme.black, child: ...)`, and do the same for the mobile branch with `mobileIndex`. Add the matching closing `)` and keep indentation clean.
2. For each row in the pushed-screens table, in that screen's main `build`, wrap the `return AppTheme.ensureForuiTheme(...)` in:
   ```dart
   return Title(
     title: '<Title> · AroundU',
     color: AppTheme.black,
     child: AppTheme.ensureForuiTheme(...same content...),
   );
   ```
   Replace `<Title>` with the table's title. Add the matching closing `)`.
3. Leave the tab widgets themselves untouched (`radar_screen`, `inbox_screen`, `chat_rooms_screen`, `settings_screen`, `admin_portal_screen`).
4. Do not touch `MaterialApp.title` in `main.dart`.

## Check it

`flutter analyze lib/features/connections/presentation/screens/main_layout.dart lib/features/auth/presentation/screens/login_screen.dart lib/features/auth/presentation/screens/reset_password_screen.dart lib/features/auth/presentation/screens/email_verification_screen.dart lib/features/onboarding/presentation/screens/profile_setup_screen.dart lib/features/onboarding/presentation/screens/location_permission_screen.dart lib/features/chat/presentation/screens/chat_screen.dart lib/features/chat/presentation/screens/local_room_screen.dart lib/features/safety/presentation/screens/blocked_users_screen.dart lib/features/settings/presentation/screens/edit_profile_screen.dart lib/features/settings/presentation/screens/legal_screens.dart` exits clean.
`grep -c "Title(" lib/features/connections/presentation/screens/main_layout.dart` → 2.
`grep -c " · AroundU" lib/features/settings/presentation/screens/legal_screens.dart` → 2.
`grep -c "Title(" lib/features/auth/presentation/screens/login_screen.dart` → 1.

## Don't touch

- Sheet widgets and dialogs (`connection_intro_sheet`, `profile_detail_sheet`, `admin_user_profile_sheet`, etc.).
- Tab screen files — their titles come from `MainLayout`.
- No new dependencies.

## STOP if

- A file has more than one `return AppTheme.ensureForuiTheme(` in the main screen's `build` where the table gives one line (line numbers may move; match by class). Wrap each screen-state return with the same title.
- A `Title` import error occurs (`Title` comes from `package:flutter/widgets.dart`, re-exported by `material_ui`, which these files already import; add `import 'package:material_ui/material_ui.dart';` only if missing).
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
