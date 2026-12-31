# Fix: Success, error, and toggle moments give no touch feedback

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/haptic-feedback
- **Needs new dependency**: `haptic_feedback` (richer haptic types: success, error, light)

## Why

AroundU already vibrates on some taps (press scale, tab bar, reactions), but the moments users notice most feel flat: a success toast, an error message, and flipping the Undercover switch have no haptic. A short tailored vibration makes those moments feel responsive.

## Where

Toast helper (`AppFeedback`) shows success, error, info, and like messages with no haptic:

```dart
// lib/core/theme/app_theme.dart:1871 — current
  static void showSuccess(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(
      context,
      message: message,
      icon: FLucideIcons.circleCheck,
      iconColor: AppTheme.activeGreen,
      duration: duration,
    );
  }

  static void showError(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _show(
      context,
      message: message,
      icon: FLucideIcons.circleAlert,
      iconColor: AppTheme.errorRed,
      duration: duration,
      isDestructive: true,
    );
  }

  static void showInfo(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(
      context,
      message: message,
      icon: FLucideIcons.info,
      iconColor: AppTheme.textSecondaryColor(context),
      duration: duration,
    );
  }

  static void showLike(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(
      context,
      message: message,
      icon: FLucideIcons.heart,
      iconColor: AppTheme.heartRed,
      duration: duration,
    );
  }
```

Undercover switch has no haptic:

```dart
// lib/features/settings/presentation/screens/settings_screen.dart:407 — current
                FSwitch(
                  value: isGhostMode,
                  onChange: (val) {
                    ref
                        .read(ghostModeControllerProvider.notifier)
                        .setGhostMode(val);
```

## The fix

Copy the catalog's `HapticsHelper` (checks `canVibrate` once, then uses `Haptics.vibrate`). Map moments as the article suggests: success → `success()`, error → `error()`, info and likes → `light()`, switch flip → `light()`.

```dart
// lib/core/utils/haptics_helper.dart — new file
import 'package:haptic_feedback/haptic_feedback.dart';

class HapticsHelper {
  HapticsHelper._();

  static bool? _canVibrate;

  static Future<void> _vibrate(HapticsType type) async {
    _canVibrate ??= await Haptics.canVibrate();
    if (_canVibrate ?? false) {
      await Haptics.vibrate(type);
    }
  }

  static Future<void> success() => _vibrate(HapticsType.success);
  static Future<void> warning() => _vibrate(HapticsType.warning);
  static Future<void> error() => _vibrate(HapticsType.error);
  static Future<void> light() => _vibrate(HapticsType.light);
  static Future<void> medium() => _vibrate(HapticsType.medium);
  static Future<void> heavy() => _vibrate(HapticsType.heavy);
  static Future<void> selection() => _vibrate(HapticsType.selection);
}
```

## Steps

1. Run `flutter pub add haptic_feedback`.
2. Create `lib/core/utils/haptics_helper.dart` with the code above.
3. `lib/core/theme/app_theme.dart`: add `import '../utils/haptics_helper.dart';`. At the top of each method body, before `_show(`:
   - `showSuccess`: `HapticsHelper.success();`
   - `showError`: `HapticsHelper.error();`
   - `showInfo`: `HapticsHelper.light();`
   - `showLike`: `HapticsHelper.light();`
4. `lib/features/settings/presentation/screens/settings_screen.dart`: add `import '../../../../core/utils/haptics_helper.dart';`. In the `FSwitch` `onChange`, add as its first line: `HapticsHelper.light();`.
5. Do not remove existing `HapticFeedback.*` calls.

## Check it

`flutter analyze lib/core/utils/haptics_helper.dart lib/core/theme/app_theme.dart lib/features/settings/presentation/screens/settings_screen.dart` exits clean.
`grep -c "HapticsHelper\." lib/core/theme/app_theme.dart` → 4.
`grep -c "HapticsHelper.light()" lib/features/settings/presentation/screens/settings_screen.dart` → 1.
`grep -c "haptic_feedback" pubspec.yaml` → 1.

## Don't touch

- Existing `HapticFeedback` calls in `aroundu_ui.dart`, `main_layout.dart`, `chat_screen.dart`, `local_room_screen.dart`, `radar_screen.dart`, `profile_reel_page.dart`.
- Other toggles/forms — this plan covers snackbar results and the Undercover switch only.
- No new permissions; the package uses the platform's built-in vibration.

## STOP if

- `flutter pub add haptic_feedback` fails.
- The snippets in "Where" don't match the current code.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
