# Fix: Keyboard comes back after a sheet closes

> Follow the steps in order. Run every check. If anything in "If STOP"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/unfocus-before-modal
- **Needs new dependency**: none

## Why

Open a profile sheet or menu while a text field is focused (a chat search, an edit-profile field, the admin user search). The keyboard closes for the sheet, then pops back when the sheet closes, even though the user was done typing. Unfocusing the real focused field before opening any sheet stops that.

## Where

None of the modal openers call `FocusManager.instance.primaryFocus?.unfocus()` (the three `FocusManager.instance.primaryFocus` matches in the app only read focus state for keyboard shortcuts).

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:782 — current (header opens profile)
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (context) =>
                      ProfileDetailSheet(userModel: targetUser),
                );
```

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:877 — current (View Profile tile)
                          controller.hide();
                          showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (context) =>
                                ProfileDetailSheet(userModel: targetUser),
                          );
```

```dart
// lib/features/chat/presentation/screens/local_room_screen.dart:781 — current
  void _openSenderProfile(UserModel user) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ProfileDetailSheet(userModel: user),
    );
  }
```

```dart
// lib/features/connections/presentation/screens/inbox_screen.dart:277 — current
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ProfileDetailSheet(userModel: user),
    );
```

```dart
// lib/features/discovery/presentation/widgets/profile_reel_page.dart:604 — current
  void _openProfileDetail(BuildContext context, UserModel user) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ProfileDetailSheet(
        userModel: user,
      ),
    );
  }
```

```dart
// lib/features/settings/presentation/screens/edit_profile_screen.dart:377 — current
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (ctx) =>
                            ProfileDetailSheet(userModel: previewUser),
                      );
```

```dart
// lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart:22 — current
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AdminUserProfileSheet(
```

## The fix

Add one line before each opener: `FocusManager.instance.primaryFocus?.unfocus();`. Use `FocusManager`, not `FocusScope.of(context)`.

```dart
// target shape
  void _openSenderProfile(UserModel user) {
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet(
      context: context,
      ...
    );
  }
```

## Steps

1. `lib/features/chat/presentation/screens/chat_screen.dart`: add `FocusManager.instance.primaryFocus?.unfocus();` as the first statement inside the `onTap` at line 779 (before `showModalBottomSheet(`), and inside the `onPress` at line 876 right after `controller.hide();` before `showModalBottomSheet(`.
2. `lib/features/chat/presentation/screens/local_room_screen.dart`: add it as the first line of `_openSenderProfile` (line 781).
3. `lib/features/connections/presentation/screens/inbox_screen.dart`: add it as the first statement before `showModalBottomSheet(` at line 277.
4. `lib/features/discovery/presentation/widgets/profile_reel_page.dart`: add it as the first line of `_openProfileDetail`.
5. `lib/features/settings/presentation/screens/edit_profile_screen.dart`: add it right before `showModalBottomSheet(` at line 377.
6. `lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart`: add it as the first line of `showAdminUserProfileSheet` before `return showModalBottomSheet<void>(`.
7. `FocusManager` comes from `package:flutter/widgets.dart`, already available through `material_ui` in all these files; add the import only if the analyzer asks.

## Check it

`flutter analyze lib/features/chat/presentation/screens/chat_screen.dart lib/features/chat/presentation/screens/local_room_screen.dart lib/features/connections/presentation/screens/inbox_screen.dart lib/features/discovery/presentation/widgets/profile_reel_page.dart lib/features/settings/presentation/screens/edit_profile_screen.dart lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart` exits clean.
`grep -c "primaryFocus?.unfocus()" lib/features/chat/presentation/screens/chat_screen.dart` → 2.
`grep -c "primaryFocus?.unfocus()" lib/features/chat/presentation/screens/local_room_screen.dart` → 1.
`grep -c "primaryFocus?.unfocus()" lib/features/connections/presentation/screens/inbox_screen.dart` → 1.
`grep -c "primaryFocus?.unfocus()" lib/features/discovery/presentation/widgets/profile_reel_page.dart` → 1.
`grep -c "primaryFocus?.unfocus()" lib/features/settings/presentation/screens/edit_profile_screen.dart` → 1.
`grep -c "primaryFocus?.unfocus()" lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart` → 1.

## Don't touch

- Dialog helpers (`AppDialogs.showAppDialog`, `showAroundUModalSheet`), pickers, date fields.
- The `FocusManager.instance.primaryFocus` reads used for keyboard shortcuts in `main_layout.dart`, `radar_screen.dart`, `profile_reel_page.dart`.
- No new dependencies.

## STOP if

- A listed `showModalBottomSheet` call already has an unfocus line above it.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
