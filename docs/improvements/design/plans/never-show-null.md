# Fix: "null" or a blank spot where a name or bio should be

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/never-show-null
- **Needs new dependency**: none

## Why

Names, bios, and emails come from Supabase and can be `null`, the literal string `"null"`, or empty. Today they go straight into `Text`, so a user can see "null" or an empty gap on a profile, a request tile, or the admin sheet. One shared guard turns all three cases into a clean placeholder or hides the block.

## Where

No shared guard exists (`orPlaceholder`, `isUsable`, `'null'` checks: none in `lib/`).

```dart
// lib/features/connections/presentation/screens/inbox_screen.dart:1706 — current
                        child: GestureDetector(
                          onTap: () => onShowProfile(context, user),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                               Text(
                                 user.name,
                                 maxLines: 1,
```

```dart
// lib/features/connections/presentation/screens/inbox_screen.dart:2034 — current
                    child: GestureDetector(
                      onTap: () => widget.onShowProfile(context, sender),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sender.name,
```

```dart
// lib/features/connections/presentation/screens/inbox_screen.dart:2241 — current
                    child: GestureDetector(
                      onTap: () => widget.onShowProfile(context, receiver),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            receiver.name,
```

```dart
// lib/features/discovery/presentation/widgets/user_profile_view.dart:118 — current
                user.name,
```

```dart
// lib/features/discovery/presentation/widgets/user_profile_view.dart:140 — current
        if (user.bio.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            user.bio,
```

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:758 — current
    final displayName = isDeleted ? 'Deleted User' : targetUser.displayName;
```

```dart
// lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart:723 — current
              if (profile.bio.isNotEmpty)
                Text(
                  profile.bio,
```

```dart
// lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart:767 — current
                value: profile.email ?? 'Not available',
                onCopy: profile.email != null
                    ? () => _copyText('Email', profile.email!)
```

```dart
// lib/features/admin/presentation/screens/admin_portal_screen.dart:498 — current
                  final email = profile.email ?? 'No email';
```

## The fix

Copy the catalog's `StringX` extension. Use `.orPlaceholder()` for text you show, and `.isUsable` to decide whether to show a block at all.

```dart
// lib/core/utils/string_extensions.dart — new file
extension StringX on String? {
  bool get isUsable {
    return this != null && this!.isNotEmpty && this != 'null';
  }

  String orPlaceholder([String placeholder = '-']) {
    if (!isUsable) return placeholder;
    return this!;
  }
}
```

## Steps

1. Create `lib/core/utils/string_extensions.dart` with the extension above.
2. In each edited file add the import:
   - from `lib/features/...` screens: `import '../../../../core/utils/string_extensions.dart';` (count `../` from the file's folder to `lib/` then `core/utils/string_extensions.dart`; `admin_portal_screen.dart`, `inbox_screen.dart`, `user_profile_view.dart`, `chat_screen.dart` need 4, `admin_user_profile_sheet.dart` 4).
3. `inbox_screen.dart`: `user.name,` → `user.name.orPlaceholder(),`; `sender.name,` → `sender.name.orPlaceholder(),`; `receiver.name,` → `receiver.name.orPlaceholder(),` (all three are `Text` children).
4. `user_profile_view.dart`: `user.name,` → `user.name.orPlaceholder(),`; `if (user.bio.isNotEmpty)` → `if (user.bio.isUsable)`; `user.bio,` → `user.bio.orPlaceholder(),`.
5. `chat_screen.dart`: `final displayName = isDeleted ? 'Deleted User' : targetUser.displayName.orPlaceholder('Deleted User');`.
6. `admin_user_profile_sheet.dart`: `if (profile.bio.isNotEmpty)` → `if (profile.bio.isUsable)`; `profile.bio,` → `profile.bio.orPlaceholder(),`; `value: profile.email ?? 'Not available',` → `value: profile.email.orPlaceholder('Not available'),`; `onCopy: profile.email != null` → `onCopy: profile.email.isUsable` (the `profile.email!` inside stays valid because `isUsable` is only true when non-null).
7. `admin_portal_screen.dart`: `final email = profile.email ?? 'No email';` → `final email = profile.email.orPlaceholder('No email');`.

## Check it

`flutter analyze lib/core/utils/string_extensions.dart lib/features/connections/presentation/screens/inbox_screen.dart lib/features/discovery/presentation/widgets/user_profile_view.dart lib/features/chat/presentation/screens/chat_screen.dart lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart lib/features/admin/presentation/screens/admin_portal_screen.dart` exits clean.
`grep -c "orPlaceholder" lib/features/connections/presentation/screens/inbox_screen.dart` → 3.
`grep -c "isUsable" lib/features/discovery/presentation/widgets/user_profile_view.dart` → 1.
`grep -c "isUsable" lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart` → 2.
`grep -c "orPlaceholder" lib/features/admin/presentation/screens/admin_portal_screen.dart` → 1.

## Don't touch

- Snackbar interpolations (`'Unliked ${user.name}.'` etc.) — those are not profile text; leave them.
- Model getters (`UserModel.displayName`) and data-layer parsing.
- No new dependencies, no refactors.

## STOP if

- Any snippet in "Where" doesn't match the current code (check the lines around the quoted text).
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
