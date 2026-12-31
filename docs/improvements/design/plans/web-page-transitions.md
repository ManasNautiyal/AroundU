# Fix: Mobile slide animations run on web and desktop

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/web-page-transitions
- **Needs new dependency**: none

## Why

AroundU ships a web build (`web/` exists), and every route uses Material's mobile slide/zoom animations. On web a page should just open. Android and iOS keep their native transitions, even in a mobile browser.

## Where

No `pageTransitionsTheme`, `PageTransitionsBuilder`, or platform branch exists in the theme:

```dart
// lib/core/theme/app_theme.dart:748 — current
  static ThemeData get darkTheme {
    final approx = foruiTouchTheme.toApproximateMaterialTheme();
    return approx.copyWith(
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      textTheme: _textTheme,
      scaffoldBackgroundColor: black,
      splashFactory: NoSplash.splashFactory,
```

```dart
// lib/core/theme/app_theme.dart:1138 — current
  static ThemeData get lightTheme {
    final approx = foruiLightTouchTheme.toApproximateMaterialTheme();
    return approx.copyWith(
      brightness: Brightness.light,
      colorScheme: lightColorScheme,
      textTheme: _lightTextTheme,
      scaffoldBackgroundColor: lightBackground,
      splashFactory: NoSplash.splashFactory,
```

`lib/core/theme/app_theme.dart` already imports `package:flutter/foundation.dart`, which provides `kIsWeb`.

## The fix

Copy the catalog's transitions theme, using full enum names, and assign it in both `ThemeData`s.

```dart
// lib/core/theme/app_theme.dart — add near the top, after the imports
const PageTransitionsTheme appPageTransitionsTheme = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: kIsWeb
        ? _NoPageTransitionsBuilder()
        : ZoomPageTransitionsBuilder(),
    TargetPlatform.iOS: kIsWeb
        ? _NoPageTransitionsBuilder()
        : CupertinoPageTransitionsBuilder(),
    TargetPlatform.macOS: _NoPageTransitionsBuilder(),
    TargetPlatform.windows: _NoPageTransitionsBuilder(),
    TargetPlatform.linux: _NoPageTransitionsBuilder(),
    TargetPlatform.fuchsia: _NoPageTransitionsBuilder(),
  },
);

class _NoPageTransitionsBuilder extends PageTransitionsBuilder {
  const _NoPageTransitionsBuilder();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}
```

```dart
// target — add after splashFactory in both darkTheme and lightTheme
      pageTransitionsTheme: appPageTransitionsTheme,
```

## Steps

1. In `lib/core/theme/app_theme.dart`, after the imports and before `class AppTheme`, add `appPageTransitionsTheme` and `_NoPageTransitionsBuilder`.
2. In `darkTheme`, add `pageTransitionsTheme: appPageTransitionsTheme,` right after `splashFactory: NoSplash.splashFactory,`.
3. In `lightTheme`, add the same line right after its `splashFactory: NoSplash.splashFactory,`.

## Check it

`flutter analyze lib/core/theme/app_theme.dart` exits clean.
`grep -c "pageTransitionsTheme: appPageTransitionsTheme" lib/core/theme/app_theme.dart` → 2.
`grep -c "_NoPageTransitionsBuilder" lib/core/theme/app_theme.dart` → 8 (class + const + 6 builder entries; adapt if count differs by formatting, the two checks above are the truth).

## Don't touch

- Routes, `MaterialPageRoute` call sites, `main.dart`, or the Forui theme.
- No new dependencies.

## STOP if

- `PageTransitionsBuilder.transitionDuration` does not exist in this Flutter version (check `flutter --version`; the app targets Flutter 3.44 where it exists).
- The theme snippets don't match.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
