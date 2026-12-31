# Fix: Taps land on a gap and do nothing

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/gesture-detector-hit-area
- **Needs new dependency**: none

## Why

AroundU uses `GestureDetector` for rows that contain an avatar, an icon, a gap, and one or two lines of text. Without a hit behavior, only the painted parts take the tap; the empty space, the gap between icon and text, and the padding ignore it. Users tap the row and miss. Setting `HitTestBehavior.opaque` makes the whole box take the tap.

## Where

These `GestureDetector`s have no `behavior` and their child has unpainted areas (paddings, gaps in a `Row`/`Column`, or plain text):

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:779 — current (chat header title)
            child: GestureDetector(
              onTap: () {
                if (isDeleted) return;
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (context) =>
                      ProfileDetailSheet(userModel: targetUser),
                );
              },
              child: Row(
```

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:1355 — current (message bubble)
      child: GestureDetector(
        onLongPress: isPending
            ? null
            : () => _openReactionSheet(message, isMe, isDeletedChat),
```

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:1659 — current (retry row)
                        GestureDetector(
                          onTap: () => _retryPendingMessage(failedPending),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                FLucideIcons.circleAlert,
                                size: 13,
                                color: AppTheme.errorRed,
                              ),
                              const SizedBox(width: 4),
```

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:1682 — current (Dismiss text)
                        GestureDetector(
                          onTap: () => _removePendingMessage(failedPending),
                          child: Text(
                            'Dismiss',
```

```dart
// lib/features/chat/presentation/screens/local_room_screen.dart:867 — current (group message bubble)
            child: GestureDetector(
              onLongPress: openSheet,
              onSecondaryTapUp: (_) => openSheet(),
```

```dart
// lib/features/connections/presentation/screens/inbox_screen.dart:1700 — current (request name)
                        child: GestureDetector(
                          onTap: () => onShowProfile(context, user),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
```

```dart
// lib/features/connections/presentation/screens/inbox_screen.dart:2028 — current (sender name)
                    child: GestureDetector(
                      onTap: () => widget.onShowProfile(context, sender),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
```

```dart
// lib/features/connections/presentation/screens/inbox_screen.dart:2235 — current (receiver name)
                    child: GestureDetector(
                      onTap: () => widget.onShowProfile(context, receiver),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
```

```dart
// lib/features/auth/presentation/screens/login_screen.dart:685 — current (Terms link)
                GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const TermsOfServiceScreen(),
                      ),
                    );
                  },
```

```dart
// lib/features/auth/presentation/screens/login_screen.dart:711 — current (Privacy link)
                GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PrivacyPolicyScreen(),
                      ),
                    );
                  },
```

## The fix

Add `behavior: HitTestBehavior.opaque,` as the first argument of each `GestureDetector` above. No other change.

```dart
// target
GestureDetector(
  behavior: HitTestBehavior.opaque,
  onTap: ...,
  child: ...,
)
```

## Steps

1. `lib/features/chat/presentation/screens/chat_screen.dart`: add the line to the `GestureDetector`s at lines 779, 1355, 1659, and 1682.
2. `lib/features/chat/presentation/screens/local_room_screen.dart`: add the line at line 867.
3. `lib/features/connections/presentation/screens/inbox_screen.dart`: add the line at lines 1700, 2028, and 2235.
4. `lib/features/auth/presentation/screens/login_screen.dart`: add the line at lines 685 and 711 (the other three in this file already have it).

## Check it

`flutter analyze lib/features/chat/presentation/screens/chat_screen.dart lib/features/chat/presentation/screens/local_room_screen.dart lib/features/connections/presentation/screens/inbox_screen.dart lib/features/auth/presentation/screens/login_screen.dart` exits clean.
`grep -c "behavior: HitTestBehavior.opaque" lib/features/chat/presentation/screens/chat_screen.dart` → 4.
`grep -c "behavior: HitTestBehavior.opaque" lib/features/chat/presentation/screens/local_room_screen.dart` → 1.
`grep -c "behavior: HitTestBehavior.opaque" lib/features/connections/presentation/screens/inbox_screen.dart` → 3.
`grep -c "behavior: HitTestBehavior.opaque" lib/features/auth/presentation/screens/login_screen.dart` → 5.

## Don't touch

- `GestureDetector`s whose child is a fully painted image or colored container (`user_profile_view.dart:92`, `admin_user_profile_sheet.dart:441`, `chat_screen.dart:1588`, `local_room_screen.dart:1040`, `message_reaction_bar.dart:286`) — already tappable on the whole area.
- `AroundUPressScale` in `aroundu_ui.dart` — already sets `opaque`.
- No new dependencies.

## STOP if

- A `GestureDetector` at one of the listed lines already has `behavior:` (code moved on).
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
