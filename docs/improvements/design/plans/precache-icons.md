# Fix: The app logo appears one frame late

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/precache-icons
- **Needs new dependency**: none

## Why

AroundU shows its app logo from bundled assets on the sign-in screen and the desktop sidebar. Flutter decodes an asset only when a widget first asks for it, so the logo pops in a frame or two late. Decode the logos before the first screen paints and they are there from frame one.

## Where

Asset images used on screen:

```dart
// lib/features/auth/presentation/screens/login_screen.dart:305 — current
                        child: Image.asset(
                          'assets/logo/app_icon.png', // check the exact path below this line
```

```dart
// lib/features/connections/presentation/screens/main_layout.dart:425 — current
      child: Image.asset(
        'assets/logo/app_icon.png',
```

Bundled logo files (from `assets/logo/`): `app_icon.png`, `app_logo.png`, `app_icon_foreground.png`.

Nothing precaches assets at startup. The only `precacheImage` call is `precacheUserImages` in `lib/core/widgets/image_helper.dart:62`, and it is called only from the radar screen for network photos.

The startup gate is `MaterialApp.builder` in `lib/main.dart`:

```dart
// lib/main.dart:169 — current
      builder: (context, child) {
        final foruiTheme = AppTheme.foruiThemeForContext(
          context,
          brightness: Brightness.dark,
        );
        return AnimatedTheme(
          data: AppTheme.darkTheme,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
          child: FTheme(
            data: foruiTheme,
            // Keep Forui motion enabled even when the OS reports reduced
            // motion, otherwise FCircularProgress loading spinners freeze.
            accessibility: foruiAccessibility(),
            child: FToaster(
              child: FTooltipGroup(
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        );
      },
```

## The fix

Add a helper in `image_helper.dart`, then wrap the app's `builder` child in a small widget that precaches the logos once and paints nothing until they are ready (a few milliseconds on a cold start).

```dart
// add to lib/core/widgets/image_helper.dart
Future<void> precacheAssetImages(
  BuildContext context,
  List<String> paths,
) async {
  for (final String path in paths) {
    await precacheImage(AssetImage(path), context);
  }
}

/// Preloads the bundled logos the user sees first. Waits for these; the rest
/// of the assets load in the background.
Future<void> preloadStartupAssets(BuildContext context) async {
  await precacheAssetImages(context, const <String>[
    'assets/logo/app_icon.png',
    'assets/logo/app_logo.png',
  ]);
  precacheAssetImages(context, const <String>[
    'assets/logo/app_icon_foreground.png',
  ]);
}
```

```dart
// add to lib/main.dart (top-level)
class _StartupPrecache extends StatefulWidget {
  const _StartupPrecache({required this.child});

  final Widget child;

  @override
  State<_StartupPrecache> createState() => _StartupPrecacheState();
}

class _StartupPrecacheState extends State<_StartupPrecache> {
  bool _ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    preloadStartupAssets(context).whenComplete(() {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const ColoredBox(color: AppTheme.black, child: SizedBox.expand());
    }
    return widget.child;
  }
}
```

## Steps

1. In `lib/core/widgets/image_helper.dart`, add `precacheAssetImages` and `preloadStartupAssets` (the file already imports `material_ui` and `foundation`).
2. In `lib/main.dart`, add `import 'core/widgets/image_helper.dart';`.
3. In `lib/main.dart`, add the `_StartupPrecache` classes.
4. In `lib/main.dart` inside `builder`, wrap the `AnimatedTheme(...)` in `_StartupPrecache(child: AnimatedTheme(...))`.

## Check it

`flutter analyze lib/main.dart lib/core/widgets/image_helper.dart` exits clean.
`grep -c "preloadStartupAssets" lib/main.dart` → 1.
`grep -c "_StartupPrecache(child: AnimatedTheme" lib/main.dart` → 1.
`grep -c "precacheAssetImages" lib/core/widgets/image_helper.dart` → 2.

## Don't touch

- `precacheUserImages` and the network photo logic.
- `login_screen.dart` and `main_layout.dart` — they keep their `Image.asset` calls.
- No new dependencies.

## STOP if

- A file in `assets/logo/` is missing (check with `ls assets/logo`).
- The `builder` in `lib/main.dart` doesn't match the quoted excerpt.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
