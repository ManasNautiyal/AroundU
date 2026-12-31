# Fix: A tapped filter chip stays half hidden at the edge

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/tab-visibility
- **Needs new dependency**: none

## Why

The admin portal has a custom horizontal filter strip (All / Pending / Resolved). On a narrow screen the last chip can be cut off at the edge, and tapping it leaves it half hidden. A custom tab strip should scroll the tapped chip fully into view.

## Where

`lib/features/admin/presentation/screens/admin_portal_screen.dart` owns the filter state `_reportStatusFilter` and builds the strip in `_buildReportFilterBar`:

```dart
// lib/features/admin/presentation/screens/admin_portal_screen.dart:822 — current
    final filters = [
      (key: 'all', label: 'All ($totalCount)'),
      (key: 'pending', label: 'Pending ($pendingCount)'),
      (key: 'resolved', label: 'Resolved ($resolvedCount)'),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Row(
        children: filters.map((item) {
          final isSelected = _reportStatusFilter == item.key;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: AroundUPressScale(
              enableHaptics: true,
              onTap: () {
                setState(() {
                  _reportStatusFilter = item.key;
                });
              },
```

## The fix

Give each chip a `GlobalKey`. On tap, after the frame, call `Scrollable.ensureVisible` on that key's context with `alignment: 0.5`.

```dart
// target — add to the State class of AdminPortalScreen (the one with _reportStatusFilter)
  final Map<String, GlobalKey> _reportFilterKeys = <String, GlobalKey>{
    'all': GlobalKey(),
    'pending': GlobalKey(),
    'resolved': GlobalKey(),
  };
```

```dart
// target — inside _buildReportFilterBar
            child: AroundUPressScale(
              key: _reportFilterKeys[item.key],
              enableHaptics: true,
              onTap: () {
                setState(() {
                  _reportStatusFilter = item.key;
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  final BuildContext? chipContext =
                      _reportFilterKeys[item.key]?.currentContext;
                  if (chipContext == null) return;
                  Scrollable.ensureVisible(
                    chipContext,
                    alignment: 0.5,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                  );
                });
              },
```

## Steps

1. In `lib/features/admin/presentation/screens/admin_portal_screen.dart`, find the State class that declares `_reportStatusFilter` and add the `_reportFilterKeys` map above.
2. In `_buildReportFilterBar`, add `key: _reportFilterKeys[item.key],` as the first argument of `AroundUPressScale`.
3. Replace the chip's `onTap` body with the target code (set state, then post-frame `Scrollable.ensureVisible`).
4. Do not add a new `StatefulWidget` — the keys live on the existing screen state.

## Check it

`flutter analyze lib/features/admin/presentation/screens/admin_portal_screen.dart` exits clean.
`grep -c "Scrollable.ensureVisible" lib/features/admin/presentation/screens/admin_portal_screen.dart` → 1.
`grep -c "_reportFilterKeys" lib/features/admin/presentation/screens/admin_portal_screen.dart` → 3.

## Don't touch

- The fade `ShaderMask` from the separate `shader-mask` plan (both changes touch `_buildReportFilterBar`; keep both).
- Selection styling, chip labels, filter logic.
- No new dependencies.

## STOP if

- `_reportStatusFilter` or `_buildReportFilterBar` doesn't match the excerpts.
- `AroundUPressScale` does not accept `key:` (it is a `StatefulWidget` with `super.key`; check `lib/core/widgets/aroundu_ui.dart`).
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
