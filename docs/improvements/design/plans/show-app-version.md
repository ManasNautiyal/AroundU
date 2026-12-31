# Fix: No one can tell which app version they run

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/show-app-version
- **Needs new dependency**: `package_info_plus` (reads app name, version, build number)

## Why

When a user reports a bug, the first question is which version they are on. AroundU shows its version nowhere, not in Settings, not on the profile. A dim version line at the bottom of Settings answers it without shipping anything new.

## Where

Nothing reads `PackageInfo`, `package_info_plus`, or `buildNumber` today. No Shorebird in `pubspec.yaml`, so no patch number is needed.

The end of the Settings body, after the Delete Account button, is the right spot:

```dart
// lib/features/settings/presentation/screens/settings_screen.dart:589 — current
        // Delete Account Button
        AroundUButton.destructive(
          label: 'Delete Account',
          prefix: const Icon(FLucideIcons.trash2, size: 16),
          onPress: () async {
            ...
          },
        ),
        // <- the Column's children list closes with `],` right after this block
```

`_SettingsBody` starts at `lib/features/settings/presentation/screens/settings_screen.dart:311` (`class _SettingsBody extends ConsumerWidget`).

## The fix

Copy the catalog's `VersionIndicator`, minus Shorebird (the app does not use Shorebird, so there is no patch number to show), and style it with the app's colors.

```dart
// lib/core/widgets/version_indicator.dart — new file
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../theme/app_theme.dart';

/// App name, version, and build number. Dim on purpose.
class VersionIndicator extends StatefulWidget {
  const VersionIndicator({super.key});

  @override
  State<VersionIndicator> createState() => _VersionIndicatorState();
}

class _VersionIndicatorState extends State<VersionIndicator> {
  String? _label;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final PackageInfo info = await PackageInfo.fromPlatform();
    if (!mounted) return;
    setState(() {
      _label = '${info.appName} ${info.version} (${info.buildNumber})';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_label == null) {
      return const SizedBox.shrink();
    }

    return Text(
      _label!,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: AppTheme.textTertiaryColor(context),
      ),
    );
  }
}
```

## Steps

1. Run `flutter pub add package_info_plus`.
2. Create `lib/core/widgets/version_indicator.dart` with the code above.
3. In `lib/features/settings/presentation/screens/settings_screen.dart`, add the import `import '../../../../core/widgets/version_indicator.dart';`.
4. In `_SettingsBody.build`, find the closing of the Delete Account button (the last child of the body `Column`), and right before the `],` that closes that `Column`'s `children:` list insert:

   ```dart
        const SizedBox(height: 20),
        const Center(child: VersionIndicator()),
   ```

5. Run `flutter pub get` so the plugin registrant is refreshed.

## Check it

`flutter analyze lib/core/widgets/version_indicator.dart lib/features/settings/presentation/screens/settings_screen.dart` exits clean.
`grep -c "VersionIndicator" lib/features/settings/presentation/screens/settings_screen.dart` → 2 (import + usage).
`grep -c "package_info_plus" pubspec.yaml` → 1.

## Don't touch

- Other settings items, the delete-account flow, or the desktop sidebar version.
- Shorebird — not used in this project.
- No other dependencies.

## STOP if

- `flutter pub add package_info_plus` fails.
- The Delete Account block or `_SettingsBody` doesn't match the excerpt.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
