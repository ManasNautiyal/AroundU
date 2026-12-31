# Fix: Tapping the current tab does nothing

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/bottom-nav-reselect
- **Needs new dependency**: none

## Why

Native app users tap the bottom tab they are already on to jump back to the top of that page. In AroundU's bottom bar, that tap is a no-op today, so users scroll back by hand. Give each tab its own scroll controller and scroll to the top on a reselect.

## Where

`lib/features/connections/presentation/screens/main_layout.dart` builds the mobile bottom bar. Its tap handler always changes the tab:

```dart
// lib/features/connections/presentation/screens/main_layout.dart:385 — current
            Expanded(
              child: SafeArea(
                bottom: false,
                top: false,
                left: false,
                right: false,
                child: IndexedStack(index: mobileIndex, children: _baseTabs),
              ),
            ),
            _MobileBottomNavBar(
              currentIndex: mobileIndex,
              chatBadgeCount: chatBadgeCount,
              roomsBadgeCount: roomsBadgeCount,
              onTap: (index) {
                HapticFeedback.selectionClick();
                ref.read(mainNavTabProvider.notifier).setTab(index);
              },
            ),
```

The tabs and state class:

```dart
// lib/features/connections/presentation/screens/main_layout.dart:32 — current
class _MainLayoutState extends ConsumerState<MainLayout> {
  String? _lastMatchUserId;
  ...
  final List<Widget> _baseTabs = const [
    RadarScreen(),
    InboxScreen(selectedTabOverride: 0),
    ChatRoomsScreen(),
    InboxScreen(selectedTabOverride: 1),
    SettingsScreen(),
  ];
```

## The fix

Create one `ScrollController` per tab. Wrap each tab page in a `PrimaryScrollController` with its controller. Their top-level vertical scroll views (`ListView`, `SingleChildScrollView`) already inherit the primary controller by default when they have no controller of their own, so they need no edits. On a tap of the current tab, animate that controller to 0.

```dart
// target — fields in _MainLayoutState
  late final List<ScrollController> _tabScrollControllers = List.generate(
    _baseTabs.length,
    (_) => ScrollController(),
  );

  @override
  void dispose() {
    for (final ScrollController controller in _tabScrollControllers) {
      controller.dispose();
    }
    super.dispose();
  }
```

```dart
// target — mobile build
            Expanded(
              child: SafeArea(
                bottom: false,
                top: false,
                left: false,
                right: false,
                child: IndexedStack(
                  index: mobileIndex,
                  children: [
                    for (var i = 0; i < _baseTabs.length; i++)
                      PrimaryScrollController(
                        controller: _tabScrollControllers[i],
                        child: _baseTabs[i],
                      ),
                  ],
                ),
              ),
            ),
            _MobileBottomNavBar(
              currentIndex: mobileIndex,
              chatBadgeCount: chatBadgeCount,
              roomsBadgeCount: roomsBadgeCount,
              onTap: (index) {
                HapticFeedback.selectionClick();
                if (index == mobileIndex) {
                  final ScrollController controller = _tabScrollControllers[index];
                  if (controller.hasClients && controller.offset > 0) {
                    controller.animateTo(
                      0,
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                    );
                  }
                  return;
                }
                ref.read(mainNavTabProvider.notifier).setTab(index);
              },
            ),
```

## Steps

1. In `lib/features/connections/presentation/screens/main_layout.dart`, add the `_tabScrollControllers` field and the `dispose()` override to `_MainLayoutState` as shown.
2. Replace the mobile `Expanded(...)` + `_MobileBottomNavBar(...)` block at lines 385-409 with the target code above.
3. Check that each tab widget's main vertical scrollable inherits the primary controller (none of `RadarScreen`, `InboxScreen`, `ChatRoomsScreen`, `SettingsScreen` passes its own `controller:` to its page-level list). If one does, pass `_tabScrollControllers[i]` to it instead.
4. The desktop sidebar is out of scope.

## Check it

`flutter analyze lib/features/connections/presentation/screens/main_layout.dart` exits clean.
`grep -c "PrimaryScrollController" lib/features/connections/presentation/screens/main_layout.dart` → 1.
`grep -c "_tabScrollControllers" lib/features/connections/presentation/screens/main_layout.dart` → 5.

## Don't touch

- `main_nav_controller.dart`, `_MobileBottomNavBar`, `_MobileNavItem`, the desktop sidebar, or the `setTab` controller.
- No new dependencies.

## STOP if

- The mobile block or `_MainLayoutState` doesn't match the excerpts.
- Any tab's page-level scrollable throws a "controller attached to multiple scroll views" error when run (that means a nested `PrimaryScrollController` conflict — report it instead of shrinking the fix).
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
