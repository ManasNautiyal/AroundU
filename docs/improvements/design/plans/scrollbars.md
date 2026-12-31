# Fix: Long lists on phones show no scroll position

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/scrollbars
- **Needs new dependency**: none

## Why

On phones, AroundU's long lists (chats, discovery, admin) show no scrollbar, so users cannot see how far down they are or how much is left. Flutter's automatic scrollbar only appears on desktop. Overriding the app's scroll behavior once adds a scrollbar on mobile too, and leaves desktop's own scrollbar in charge there.

## Where

`lib/main.dart` sets a custom scroll behavior that changes drag devices only:

```dart
// lib/main.dart:70 — current
/// Enables mouse dragging, trackpad gestures, and touch on Flutter Web & Desktop.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
      };
}
```

```dart
// lib/main.dart:174 — current
      scrollBehavior: const AppScrollBehavior(),
```

## The fix

Copy the catalog's `AlwaysScrollbarBehavior` into the existing `AppScrollBehavior`: override `buildScrollbar` to wrap every vertical scrollable in a `Scrollbar` with its controller. Scrollables like `PageView`, `DropdownButton`, and single-line inputs already opt out on their own.

```dart
// target
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
      };

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return Scrollbar(
      controller: details.controller,
      child: child,
    );
  }
}
```

## Steps

1. In `lib/main.dart`, add the `buildScrollbar` override to `AppScrollBehavior` as shown. Nothing else changes; `scrollBehavior: const AppScrollBehavior(),` already wires it into `MaterialApp`.

## Check it

`flutter analyze lib/main.dart` exits clean.
`grep -c "buildScrollbar" lib/main.dart` → 1.
`grep -c "Scrollbar(" lib/main.dart` → 1.

## Don't touch

- Individual `ListView` / `SingleChildScrollView` widgets — no manual `Scrollbar` wrappers.
- The `dragDevices` override.
- No new dependencies.

## STOP if

- `AppScrollBehavior` doesn't match the excerpt.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
