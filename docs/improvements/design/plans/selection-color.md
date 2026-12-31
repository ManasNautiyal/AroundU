# Fix: Text selection uses the wrong colors

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/selection-color
- **Needs new dependency**: none

## Why

Material fills text selection with its default tinted blue, which clashes with AroundU's black and red design. Selecting text in chat, settings, and every field should use the app's brand red so the selection feels part of the app.

## Where

`ThemeData` in both themes sets no `textSelectionTheme`:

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

The brand accent is `AppTheme.heartRed` (`Color(0xFFFF3B56)`).

## The fix

```dart
// target, add to both darkTheme and lightTheme right after splashFactory
      textSelectionTheme: TextSelectionThemeData(
        selectionColor: heartRed.withValues(alpha: 0.35),
        selectionHandleColor: heartRed,
        cursorColor: heartRed,
      ),
```

Material's `TextField`, Forui `FTextField` (which wraps `EditableText`), and `SelectableText` all read this theme.

## Steps

1. In `lib/core/theme/app_theme.dart`, in `darkTheme` after `splashFactory: NoSplash.splashFactory,`, add the `textSelectionTheme:` block above.
2. In `lightTheme`, after its `splashFactory: NoSplash.splashFactory,`, add the same block (heartRed works on both light and dark).

## Check it

`flutter analyze lib/core/theme/app_theme.dart` exits clean.
`grep -c "textSelectionTheme" lib/core/theme/app_theme.dart` → 2.

## Don't touch

- Input borders, `cursorColor` on individual fields, or the Forui theme.
- No new dependencies.

## STOP if

- The code at either location doesn't match the quoted excerpt.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
