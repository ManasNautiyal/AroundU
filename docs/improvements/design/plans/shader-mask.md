# Fix: A horizontal row gives no hint that it scrolls

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/shader-mask
- **Needs new dependency**: none

## Why

AroundU has one horizontal scrollable: the report filter strip in the admin portal. When all chips fit or a chip is cut sharply at the right edge, nothing tells the user more chips can be reached by swiping. A soft fade on the right edge signals that the row scrolls.

## Where

```dart
// lib/features/admin/presentation/screens/admin_portal_screen.dart:830 — current
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Row(
        children: filters.map((item) {
```

## The fix

Wrap the horizontal scroll view in a horizontal `ShaderMask` with a right-edge fade. The mask is alpha only, so it works in dark and light mode.

```dart
// target
    return ShaderMask(
      shaderCallback: (Rect bounds) {
        return const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0xFFFFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: <double>[0.0, 0.78, 0.9, 1.0],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Row(
          children: filters.map((item) {
            ...
          }).toList(),
        ),
      ),
    );
```

## Steps

1. In `lib/features/admin/presentation/screens/admin_portal_screen.dart`, inside `_buildReportFilterBar`, wrap the returned `SingleChildScrollView` in the `ShaderMask` above. Do not change the `SingleChildScrollView` itself or the chips.
2. Run `dart format lib/features/admin/presentation/screens/admin_portal_screen.dart` only if the project formats changed files (it is allowed here since the file changed).

## Check it

`flutter analyze lib/features/admin/presentation/screens/admin_portal_screen.dart` exits clean.
`grep -c "ShaderMask(" lib/features/admin/presentation/screens/admin_portal_screen.dart` → 1.
`grep -c "BlendMode.dstIn" lib/features/admin/presentation/screens/admin_portal_screen.dart` → 1.

## Don't touch

- The filter chip widgets, the state logic, or any other scrollable.
- No new dependencies, no reusable widget file.

## STOP if

- The code at the location in "Where" doesn't match the quoted excerpt.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
