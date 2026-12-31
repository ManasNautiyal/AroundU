# Fix: Large system text size breaks layouts

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/text-scale-factor
- **Needs new dependency**: none

## Why

Users who raise their phone's text size to 1.5× or 1.8× get overflowing rows, clipped buttons, and broken cards in AroundU because text scaling is uncapped. Clamping the app-wide text scale at 1.1 keeps the user's preference for slightly larger text without breaking layouts.

## Where

`MaterialApp.builder` in `lib/main.dart` sets up themes and toasters but never limits `textScaler`:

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

No `textScaler` or `textScaleFactor` appears anywhere in `lib/`.

## The fix

Copy the catalog's clamp: wrap the builder's child in a `MediaQuery` whose `textScaler` is clamped to `maxScaleFactor: 1.1`.

```dart
// target builder
      builder: (context, child) {
        final foruiTheme = AppTheme.foruiThemeForContext(
          context,
          brightness: Brightness.dark,
        );
        final MediaQueryData mediaQueryData = MediaQuery.of(context);
        return MediaQuery(
          data: mediaQueryData.copyWith(
            textScaler: mediaQueryData.textScaler.clamp(
              maxScaleFactor: 1.1,
            ),
          ),
          child: AnimatedTheme(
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
          ),
        );
      },
```

If the `precache-icons` plan is already applied, keep its `_StartupPrecache(...)` wrapper around the `AnimatedTheme(...)` inside this `MediaQuery`; both wrappers compose.

## Steps

1. In `lib/main.dart`, inside `MaterialApp.builder`, add the `mediaQueryData` line and wrap the returned `AnimatedTheme(...)` in `MediaQuery(data: ..., child: ...)` as shown, re-indenting the block and adding the one extra closing `),`.
2. Do not change anything else in `builder`.

## Check it

`flutter analyze lib/main.dart` exits clean.
`grep -c "maxScaleFactor: 1.1" lib/main.dart` → 1.
`grep -c "mediaQueryData.textScaler.clamp" lib/main.dart` → 1.

## Don't touch

- Individual font sizes, `AppTheme.sora`, Forui theme text styles.
- No new dependencies.

## STOP if

- The builder doesn't match the excerpt (e.g. another plan changed its shape — adapt the wrapper around the current return value).
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
