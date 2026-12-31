# Fix: Full-screen sheets use the dated old bottom-sheet motion

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/adaptive-sheet-route
- **Needs new dependency**: `stupid_simple_sheet` (modern rounded sheet route for iOS 26 and a matching plain sheet on Android — the article's fix)

## Why

AroundU opens full-screen profile sheets and the admin profile sheet with Material's `showModalBottomSheet(isScrollControlled: true)`. They slide up mechanically and lack the modern rounded, pull-down sheet look that iOS 26 and current Android apps use. An adaptive sheet route gives both platforms the modern sheet and a pull-down-to-close gesture.

## Where

Seven full-screen modals use `showModalBottomSheet` with `isScrollControlled: true`:

```dart
// lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart:22 — current
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AdminUserProfileSheet(
      userId: userId,
      initialProfile: initialProfile,
      roleLabel: roleLabel,
      isReportedRole: isReportedRole,
    ),
  );
```

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:782 — current
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (context) =>
                      ProfileDetailSheet(userModel: targetUser),
                );
```

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:877 — current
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

Small, non-scrolling sheets and dialogs already go through `showAroundUModalSheet` / `AppDialogs` and are out of scope.

## The fix

Copy the article's extension on `Widget` and push each sheet with `Navigator.of(context).push(sheet.asAdaptiveSheetRoute())`. The sheet widgets (`ProfileDetailSheet`, `AdminUserProfileSheet`) stay as they are.

```dart
// lib/core/utils/adaptive_sheet_route.dart — new file
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stupid_simple_sheet/stupid_simple_sheet.dart';

extension WidgetX on Widget {
  Route<T> asAdaptiveSheetRoute<T>() {
    final bool isIos = defaultTargetPlatform == TargetPlatform.iOS;

    if (isIos) {
      return StupidSimpleGlassSheetRoute(
        child: this,
        blurBehindBarrier: false,
      );
    } else {
      return StupidSimpleSheetRoute(
        child: this,
      );
    }
  }
}
```

```dart
// target shape, e.g. local_room_screen.dart
  void _openSenderProfile(UserModel user) {
    Navigator.of(context).push(
      ProfileDetailSheet(userModel: user).asAdaptiveSheetRoute(),
    );
  }
```

## Steps

1. Run `flutter pub add stupid_simple_sheet`.
2. Create `lib/core/utils/adaptive_sheet_route.dart` with the code above. (The package's route constructors may need an explicit type argument in this Dart SDK; if the analyzer complains about returning `Route<T>`, write `Route<T> asAdaptiveSheetRoute<T>()` and `StupidSimpleGlassSheetRoute<T>(...)` / `StupidSimpleSheetRoute<T>(...)` in the two return statements.)
3. `lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart`: add `import '../../../../core/utils/adaptive_sheet_route.dart';`; replace the whole `return showModalBottomSheet<void>(...);` with:
   ```dart
   return Navigator.of(context).push<void>(
     AdminUserProfileSheet(
       userId: userId,
       initialProfile: initialProfile,
       roleLabel: roleLabel,
       isReportedRole: isReportedRole,
     ).asAdaptiveSheetRoute(),
   );
   ```
4. `lib/features/chat/presentation/screens/chat_screen.dart`: add the import (`../../../../core/utils/adaptive_sheet_route.dart`); at line 782 replace the `showModalBottomSheet(...)` statement with:
   ```dart
   Navigator.of(context).push(
     ProfileDetailSheet(userModel: targetUser).asAdaptiveSheetRoute(),
   );
   ```
   and at line 877, inside `onPress` after `controller.hide();`, replace `showModalBottomSheet(...)` with:
   ```dart
   Navigator.of(context).push(
     ProfileDetailSheet(userModel: targetUser).asAdaptiveSheetRoute(),
   );
   ```
   (keep `controller.hide();` before it).
5. `lib/features/chat/presentation/screens/local_room_screen.dart`: add the import; in `_openSenderProfile` replace the `showModalBottomSheet(...)` with `Navigator.of(context).push(ProfileDetailSheet(userModel: user).asAdaptiveSheetRoute());`.
6. `lib/features/connections/presentation/screens/inbox_screen.dart`: add the import (`../../../../core/utils/adaptive_sheet_route.dart`); replace the `showModalBottomSheet(...)` at line 277 with `Navigator.of(context).push(ProfileDetailSheet(userModel: user).asAdaptiveSheetRoute());`.
7. `lib/features/discovery/presentation/widgets/profile_reel_page.dart`: add the import (`../../../../core/utils/adaptive_sheet_route.dart`); in `_openProfileDetail` replace the `showModalBottomSheet(...)` with `Navigator.of(context).push(ProfileDetailSheet(userModel: user).asAdaptiveSheetRoute());`.
8. `lib/features/settings/presentation/screens/edit_profile_screen.dart`: add the import (`../../../../core/utils/adaptive_sheet_route.dart`); replace the `showModalBottomSheet(...)` at line 377 with `Navigator.of(context).push(ProfileDetailSheet(userModel: previewUser).asAdaptiveSheetRoute());`.

## Check it

`flutter analyze lib/core/utils/adaptive_sheet_route.dart lib/features/admin/presentation/widgets/admin_user_profile_sheet.dart lib/features/chat/presentation/screens/chat_screen.dart lib/features/chat/presentation/screens/local_room_screen.dart lib/features/connections/presentation/screens/inbox_screen.dart lib/features/discovery/presentation/widgets/profile_reel_page.dart lib/features/settings/presentation/screens/edit_profile_screen.dart` exits clean.
`grep -c "asAdaptiveSheetRoute" lib/features/chat/presentation/screens/chat_screen.dart` → 2.
`grep -c "showModalBottomSheet" lib/features/chat/presentation/screens/chat_screen.dart` → 0.
`grep -c "showModalBottomSheet" lib/features/connections/presentation/screens/inbox_screen.dart` → 0.
`grep -c "asAdaptiveSheetRoute" lib/features/settings/presentation/screens/edit_profile_screen.dart` → 1.
`grep -c "stupid_simple_sheet" pubspec.yaml` → 1.

## Don't touch

- `showAroundUModalSheet` (`lib/core/widgets/aroundu_ui.dart`) and `AppDialogs` — they use Forui routes and stay as they are.
- The inside of `ProfileDetailSheet` and `AdminUserProfileSheet`.
- No other dependencies.

## STOP if

- `flutter pub add stupid_simple_sheet` fails or the package's route classes differ from the article (check the installed package README before adapting).
- A `showModalBottomSheet` location doesn't match the excerpts.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
