# Fix: Users never discover swipe actions

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/flutter-slidable-controller
- **Needs new dependency**: `flutter_slidable` (lets the app open a swipe action by itself to show it exists)

## Why

AroundU hides delete, remove, accept, and reply actions behind swipes on chat tiles, requests, and messages. Nothing ever opens them, so most users never learn they exist. Show the delete action once, on the first chat tile, by opening and closing it on its own.

## Where

All five swipe actions use `Dismissible`, which cannot be opened programmatically:

```dart
// lib/features/connections/presentation/screens/inbox_screen.dart:1254 — current (MatchTile)
      return Dismissible(
        key: ValueKey('match-tile-${connection.id}'),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: AppTheme.heartRed.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                FLucideIcons.trash2,
                color: AppTheme.heartRed,
                size: 18,
              ),
              const SizedBox(width: 6),
              Text(
                'Delete',
                style: AppTheme.sora(
                  color: AppTheme.heartRed,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        confirmDismiss: (_) => handleDeleteChat(),
        child: AroundUPressScale(
```

```dart
// lib/features/connections/presentation/screens/inbox_screen.dart:1830 — current (outgoing request)
          return Dismissible(
            key: Key('out_req_${request.id}'),
            direction: _isProcessing
                ? DismissDirection.none
                : DismissDirection.endToStart,
            confirmDismiss: (_) => _handleRemoveRequest(
              user: user,
              currentUserId: currentUserId,
              isOutgoing: true,
              showErrorFeedback: false,
            ),
```

```dart
// lib/features/connections/presentation/screens/inbox_screen.dart:1861 — current (incoming request)
        return Dismissible(
          key: Key('in_req_${request.id}'),
          direction: _isProcessing
              ? DismissDirection.none
              : DismissDirection.horizontal,
          confirmDismiss: (direction) {
            if (direction == DismissDirection.startToEnd) {
              return _handleAcceptRequest(
                user: user,
                currentUserId: currentUserId,
                openChatOnFallback: false,
              );
            }
            return _handleRemoveRequest(
              user: user,
              currentUserId: currentUserId,
              isOutgoing: false,
              showErrorFeedback: false,
            );
          },
```

```dart
// lib/features/chat/presentation/screens/chat_screen.dart:1425 — current (swipe right to reply)
      interactive = Dismissible(
        key: Key('reply_${message.id}'),
        direction: DismissDirection.startToEnd,
        confirmDismiss: (_) async {
          HapticFeedback.lightImpact();
          _startReply(message, isMe);
          return false;
        },
```

```dart
// lib/features/chat/presentation/screens/local_room_screen.dart:842 — current (swipe right to reply)
          child: Dismissible(
            key: Key('preply_${message.id}'),
            direction: message.isDeleted
                ? DismissDirection.none
                : DismissDirection.startToEnd,
            confirmDismiss: (_) async {
              HapticFeedback.lightImpact();
              setState(() {
                _replyTo = ReplyToModel(
                  messageId: message.id,
                  senderName: senderName,
                  text: message.text,
                );
              });
              _composerFocusNode.requestFocus();
```

`MatchTile` is a `ConsumerWidget` defined at `lib/features/connections/presentation/screens/inbox_screen.dart:1100` and is built from the primary chat list at around line 830:

```dart
        return MatchTile(
          connection: connection,
          currentUserId: currentUserId,
          theme: theme,
          isSelected: isDesktop && _selectedMatchId == connection.id,
```

## The fix

Use `Slidable` with a `SlidableController` on all five places. On the first chat tile only, run a one-time preview (open the delete action, hold, close) gated by a saved flag in shared preferences, so it never runs again once seen.

```dart
// lib/core/utils/swipe_hint_prefs.dart — new file
import 'package:shared_preferences/shared_preferences.dart';

class SwipeHint {
  SwipeHint._();

  static const String _key = 'swipe_hint_shown';

  /// True only the first time it is called on this device. Persists the flag.
  static Future<bool> claim() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_key) == true) return false;
    await prefs.setBool(_key, true);
    return true;
  }
}
```

```dart
// target pattern for MatchTile
class MatchTile extends ConsumerStatefulWidget {
  // ...existing fields...
  final bool isFirst;

  const MatchTile({
    super.key,
    // ...existing required params...
    this.isFirst = false,
  });
  // ...
}

class _MatchTileState extends ConsumerState<MatchTile>
    with SingleTickerProviderStateMixin {
  late final SlidableController _slideController;

  @override
  void initState() {
    super.initState();
    _slideController = SlidableController(this);
    if (widget.isFirst) _maybeShowHint();
  }

  Future<void> _maybeShowHint() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    if (!await SwipeHint.claim()) return;
    if (!mounted) return;
    await _slideController.openEndActionPane(
      duration: const Duration(milliseconds: 400),
    );
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;
    await _slideController.close(duration: const Duration(milliseconds: 300));
  }

  @override
  void dispose() {
    _slideController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ...existing match tile code, replace the `return Dismissible(...)` with:
    return Slidable(
      controller: _slideController,
      endActionPane: ActionPane(
        extentRatio: 0.28,
        motion: const DrawerMotion(),
        children: [
          SlidableAction(
            onPressed: (_) => handleDeleteChat(),
            backgroundColor: AppTheme.heartRed.withValues(alpha: 0.16),
            foregroundColor: AppTheme.heartRed,
            icon: FLucideIcons.trash2,
            label: 'Delete',
          ),
        ],
      ),
      child: AroundUPressScale(
        // ...unchanged existing child...
      ),
    );
  }
}
```

For the other four spots, use the same `Slidable` shape without the preview. An `ActionPane` needs at least one `SlidableAction`. Because `SlidableAction` takes a full-width colored pill, style it with `backgroundColor: Colors.transparent` and `foregroundColor: AppTheme.<existing color>`, and keep the existing icon + label text the `Dismissible` background showed (wrap the existing background `Container` in `SlidableAction`'s icon/label or use `CustomSlidableAction` to keep the exact background widget).

## Steps

1. Run `flutter pub add flutter_slidable`.
2. Create `lib/core/utils/swipe_hint_prefs.dart` with the code above.
3. `lib/features/connections/presentation/screens/inbox_screen.dart`:
   - Add `import 'package:flutter_slidable/flutter_slidable.dart';` and the `SwipeHint` import.
   - Convert `MatchTile` (line 1100) from `ConsumerWidget` to `ConsumerStatefulWidget` with the controller and preview shown above. Replace its `Dismissible` (line 1254) with `Slidable` + `endActionPane` calling `handleDeleteChat()` on press.
   - At the `MatchTile(` call site (around line 830) pass `isFirst: index == 0,`.
   - Replace the outgoing-request `Dismissible` (line 1830) with `Slidable(controller: SlidableController(this), endActionPane: ActionPane(extentRatio: 0.28, motion: const DrawerMotion(), children: [SlidableAction(onPressed: _isProcessing ? null : (_) => _handleRemoveRequest(user: user, currentUserId: currentUserId, isOutgoing: true, showErrorFeedback: false), backgroundColor: Colors.transparent, foregroundColor: AppTheme.errorRed, icon: FLucideIcons.trash2, label: 'Remove')]), child: ...existing child...)`. If `_isProcessing` disables it, also set `enabled: !_isProcessing` on the `Slidable` (check the installed `flutter_slidable` API; if no `enabled`, keep `onPressed: null`).
   - Replace the incoming-request `Dismissible` (line 1861) with `Slidable` having `startActionPane` (accept: `onPressed: ... _handleAcceptRequest(...)`, `foregroundColor: AppTheme.activeGreen`, `icon: FLucideIcons.check`, `label: 'Accept'`) and `endActionPane` (remove: `_handleRemoveRequest(... isOutgoing: false ...)`, `foregroundColor: AppTheme.errorRed`, `icon: FLucideIcons.x`, `label: 'Remove'`), both guarded by `_isProcessing`.
4. `lib/features/chat/presentation/screens/chat_screen.dart`: replace the `Dismissible` at line 1425 with `Slidable(key: Key('reply_${message.id}'), startActionPane: ActionPane(extentRatio: 0.2, motion: const DrawerMotion(), children: [SlidableAction(onPressed: (_) { HapticFeedback.lightImpact(); _startReply(message, isMe); }, backgroundColor: Colors.transparent, foregroundColor: AppTheme.textSecondary, icon: FLucideIcons.reply, label: 'Reply')]), child: ...existing Dismissible child...)`.
5. `lib/features/chat/presentation/screens/local_room_screen.dart`: replace the `Dismissible` at line 842 with `Slidable(key: Key('preply_${message.id}'), startActionPane: ...` using the existing confirm body (`HapticFeedback.lightImpact(); setState(() { _replyTo = ReplyToModel(...); }); _composerFocusNode.requestFocus();`), and when `message.isDeleted` pass `false` for the action's `onPressed` (or set `enabled: false` if supported) so deleted messages cannot be swiped.
6. Add the `flutter_slidable` import where used.

## Check it

`flutter analyze lib/features/connections/presentation/screens/inbox_screen.dart lib/features/chat/presentation/screens/chat_screen.dart lib/features/chat/presentation/screens/local_room_screen.dart lib/core/utils/swipe_hint_prefs.dart` exits clean.
`grep -c "Dismissible" lib/features/connections/presentation/screens/inbox_screen.dart` → 0.
`grep -c "Dismissible" lib/features/chat/presentation/screens/chat_screen.dart` → 0.
`grep -c "Dismissible" lib/features/chat/presentation/screens/local_room_screen.dart` → 0.
`grep -c "SwipeHint.claim" lib/features/connections/presentation/screens/inbox_screen.dart` → 1.

## Don't touch

- The delete/accept/remove logic and messages (`handleDeleteChat`, `_handleAcceptRequest`, `_handleRemoveRequest`, `_startReply`). Only the gesture wrapper changes.
- The match overlay and other non-swipe lists.
- No haptics changes beyond moving the existing `HapticFeedback.lightImpact()` into the swipe action callback.

## STOP if

- `flutter_slidable` cannot be added or its API differs from `SlidableController(this)` / `openEndActionPane` (check the package README in the pub cache before adapting).
- `MatchTile`'s constructor or call site doesn't match the excerpt.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
