# Fix: The keyboard stays open while scrolling forms and search results

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/dismiss-keyboard-on-scroll
- **Needs new dependency**: none

## Why

When a user finishes typing an email, a room name, or a search query and scrolls to see more, the keyboard stays up and covers half the screen. Scrolling means they are done with the field, so the keyboard should slide away. Chat message lists are the exception: users scroll while still typing there, so they keep the default.

## Where

No scrollable in the app sets `keyboardDismissBehavior`. These scrollables hold a text field and are not chat message lists:

| Location | Scrollable |
| --- | --- |
| `lib/features/auth/presentation/screens/login_screen.dart:290` | `SingleChildScrollView` (sign-in form) |
| `lib/features/auth/presentation/screens/login_screen.dart:896` | `SingleChildScrollView` (sign-up form) |
| `lib/features/auth/presentation/screens/reset_password_screen.dart:97` | `SingleChildScrollView` |
| `lib/features/settings/presentation/screens/settings_screen.dart:107` | `SingleChildScrollView` (desktop sheet body) |
| `lib/features/settings/presentation/screens/settings_screen.dart:167` | `SingleChildScrollView` (mobile sheet body) |
| `lib/features/settings/presentation/screens/settings_screen.dart:238` | `SingleChildScrollView` (full-screen body) |
| `lib/features/settings/presentation/screens/settings_screen.dart:919` | `SingleChildScrollView` (delete-account dialog with password field) |
| `lib/features/settings/presentation/screens/edit_profile_screen.dart:423` | `SingleChildScrollView` |
| `lib/features/onboarding/presentation/screens/profile_setup_screen.dart:379` | `SingleChildScrollView` |
| `lib/features/onboarding/presentation/screens/profile_setup_screen.dart:510` | `SingleChildScrollView` |
| `lib/features/onboarding/presentation/screens/profile_setup_screen.dart:645` | `SingleChildScrollView` |
| `lib/features/chat/presentation/widgets/create_room_sheet.dart:224` | `SingleChildScrollView` (room name + description) |
| `lib/features/chat/presentation/screens/chat_rooms_screen.dart:423` | `ListView.builder` (search + rooms) |
| `lib/features/connections/presentation/screens/inbox_screen.dart:824` | `ListView.separated` |
| `lib/features/connections/presentation/screens/inbox_screen.dart:877` | `ListView.builder` |
| `lib/features/connections/presentation/screens/inbox_screen.dart:967` | `ListView.separated` |
| `lib/features/connections/presentation/screens/inbox_screen.dart:996` | `ListView.separated` |
| `lib/features/connections/presentation/screens/inbox_screen.dart:1053` | `ListView.builder` |
| `lib/features/connections/presentation/screens/inbox_screen.dart:1083` | `ListView.builder` |
| `lib/features/connections/presentation/widgets/connection_intro_sheet.dart:42` | `SingleChildScrollView` (autofocus message field) |
| `lib/features/admin/presentation/screens/admin_portal_screen.dart:483` | `ListView.separated` (users tab with search) |
| `lib/features/admin/presentation/screens/admin_portal_screen.dart:789` | `ListView.separated` (reports tab) |
| `lib/features/admin/presentation/screens/admin_portal_screen.dart:1464` | `ListView.separated` (rooms tab) |

For example:

```dart
// lib/features/auth/presentation/screens/login_screen.dart:290 — current
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
```

## The fix

Add `keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,` to each scrollable in the table. Nothing else changes.

```dart
// target
SingleChildScrollView(
  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
  ...
)

ListView.builder(
  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
  ...
)
```

## Steps

1. Open each of the 23 locations in the table and add the line `keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,` immediately after the scrollable constructor's opening `(` (before or after `padding:`).
2. Do this for every matching line number; if a line number moved, find the scrollable by the file and the quoted code around it.

## Check it

`flutter analyze lib/features/auth/presentation/screens/login_screen.dart lib/features/auth/presentation/screens/reset_password_screen.dart lib/features/settings/presentation/screens/settings_screen.dart lib/features/settings/presentation/screens/edit_profile_screen.dart lib/features/onboarding/presentation/screens/profile_setup_screen.dart lib/features/chat/presentation/widgets/create_room_sheet.dart lib/features/chat/presentation/screens/chat_rooms_screen.dart lib/features/connections/presentation/screens/inbox_screen.dart lib/features/connections/presentation/widgets/connection_intro_sheet.dart lib/features/admin/presentation/screens/admin_portal_screen.dart` exits clean.
`grep -c "keyboardDismissBehavior" lib/features/connections/presentation/screens/inbox_screen.dart` → 6.
`grep -c "keyboardDismissBehavior" lib/features/settings/presentation/screens/settings_screen.dart` → 4.
`grep -c "keyboardDismissBehavior" lib/features/onboarding/presentation/screens/profile_setup_screen.dart` → 3.
`grep -c "keyboardDismissBehavior" lib/features/auth/presentation/screens/login_screen.dart` → 2.
`grep -c "keyboardDismissBehavior" lib/features/admin/presentation/screens/admin_portal_screen.dart` → 3.

## Don't touch

- Chat message lists: `lib/features/chat/presentation/screens/chat_screen.dart:1049` and `lib/features/chat/presentation/screens/local_room_screen.dart:637` — leave them on the default (`manual`).
- Scrollables with no text field (legal pages, blocked users, profile sheets, admin overview).
- No new dependencies.

## STOP if

- A file has fewer scrollables than the table says and the code doesn't match (line numbers moved — match by file and surrounding code).
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
