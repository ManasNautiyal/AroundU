# Fix: Tapping the iPhone status bar does not scroll the chat to the top

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/statusbar-tap-scroll
- **Needs new dependency**: none

## Why

On iOS, tapping the status bar scrolls the page to the top. Flutter does this for free through the scaffold, but a custom `ScrollController` disconnects it. The chat and room screens own a `_scrollController`, so the status bar tap does nothing there. Providing the controller above the scaffold restores the native gesture.

## Where

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:90 — current
  final _scrollController = ScrollController();
```

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:758 — current
    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
        childPad: false,
        header: FHeader.nested(
```

```dart
// lib/features/chat/presentation/screens/local_room_screen.dart:50 — current
  final _scrollController = ScrollController();
```

```dart
// lib/features/chat/presentation/screens/local_room_screen.dart:449 — current
    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.black),
        childPad: false,
        header: FHeader.nested(
```

Neither file has a `PrimaryScrollController`.

## The fix

Wrap each screen's `FScaffold` in `PrimaryScrollController(controller: _scrollController, child: ...)`, keeping the same controller on the `ListView`.

```dart
// target for both files
    return AppTheme.ensureForuiTheme(
      context,
      PrimaryScrollController(
        controller: _scrollController,
        child: FScaffold(
          scaffoldStyle: ...,
          ...rest of FScaffold unchanged...
        ),
      ),
    );
```

## Steps

1. `lib/features/chat/presentation/screens/chat_screen.dart`: in `build`, wrap the `FScaffold(...)` at line 761 with `PrimaryScrollController(controller: _scrollController, child: FScaffold(...))`. Add the matching closing `),` after the `FScaffold`'s closing paren.
2. `lib/features/chat/presentation/screens/local_room_screen.dart`: do the same for the `FScaffold(...)` at line 451.

## Check it

`flutter analyze lib/features/chat/presentation/screens/chat_screen.dart lib/features/chat/presentation/screens/local_room_screen.dart` exits clean.
`grep -c "PrimaryScrollController" lib/features/chat/presentation/screens/chat_screen.dart` → 1.
`grep -c "PrimaryScrollController" lib/features/chat/presentation/screens/local_room_screen.dart` → 1.

## Don't touch

- The `_scrollController` usage on the message `ListView.builder` (keep `controller: _scrollController`).
- Other screens — they use the default primary controller already.
- No new dependencies.

## STOP if

- The `FScaffold` is not the direct child of `AppTheme.ensureForuiTheme` as quoted.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
