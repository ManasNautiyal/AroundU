# Fix: Users never hear what changed after an update

> Follow the steps in order. Run every check. If anything in "STOP if"
> happens, stop and report instead of improvising.

- **Link**: https://flutterpro.design/details/md/in-app-changelog
- **Needs new dependency**: `pub_semver` (version comparison) and `package_info_plus` (reads the app version)

## Why

After an update, AroundU opens with no word about what changed. Fixes and new features go unnoticed, and users who asked for them never see that they were heard. A short "What's new" list on the first open after an update closes that gap.

## Where

The app has no changelog today. Nothing matches the hunt patterns.

`lib/main.dart` owns app startup and the root navigator:

```dart
// lib/main.dart:113 — current
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();
```

```dart
// lib/main.dart:121 — current
  @override
  void initState() {
    super.initState();
    try {
      _authSubscription =
          SupabaseConfig.client.auth.onAuthStateChange.listen((data) {
        if (data.event == AuthChangeEvent.passwordRecovery) {
          _openResetPasswordScreen();
        }
      });
    } catch (_) {
      // Ignored if Supabase client is not yet initialized (e.g. in unit/widget tests)
    }
  }
```

`pubspec.yaml` already has `shared_preferences: ^2.2.3` and `version: 1.0.0+1`.

## The fix

Keep a versioned map of changes. On app start, compare the running version to the last seen version in shared preferences. If the user is on a new version, show the unseen entries once and save the new version. First install shows nothing.

## Steps

1. Add the two packages.

   ```bash
   flutter pub add pub_semver package_info_plus
   ```

2. Create `lib/core/services/changelog_service.dart`:

   ```dart
   import 'package:package_info_plus/package_info_plus.dart';
   import 'package:pub_semver/pub_semver.dart';
   import 'package:shared_preferences/shared_preferences.dart';

   /// Every release adds an entry here. Write changes as short lines the user
   /// can read in plain words. Future entries go above older ones.
   const Map<String, List<String>> _changelog = {
     '1.0.0': [
       'Discover people around you and chat in real time.',
       'Group chats for nearby rooms.',
       'A calmer, smoother design across the whole app.',
     ],
   };

   class ChangelogService {
     ChangelogService._();

     static const String _lastSeenKey = 'last_seen_version';

     /// Returns the running version and the unseen changes, or null when
     /// there is nothing to show (first install, same version, empty entry).
     static Future<({String currentVersion, List<String> changes})?>
         unseen() async {
       final PackageInfo info = await PackageInfo.fromPlatform();
       final String current = info.version;
       final SharedPreferences prefs = await SharedPreferences.getInstance();
       final String? lastSeen = prefs.getString(_lastSeenKey);

       // First install: nothing to catch up on.
       if (lastSeen == null) {
         await prefs.setString(_lastSeenKey, current);
         return null;
       }

       // Already up to date.
       if (lastSeen == current) return null;

       final Version last = Version.parse(lastSeen);
       final Version now = Version.parse(current);
       final List<String> changes = <String>[];

       for (final MapEntry<String, List<String>> entry in _changelog.entries) {
         final Version entryVersion = Version.parse(entry.key);
         if (entryVersion > last && entryVersion <= now) {
           changes.addAll(entry.value);
         }
       }

       if (changes.isEmpty) {
         await prefs.setString(_lastSeenKey, current);
         return null;
       }

       return (currentVersion: current, changes: changes);
     }

     static Future<void> markSeen(String version) async {
       final SharedPreferences prefs = await SharedPreferences.getInstance();
       await prefs.setString(_lastSeenKey, version);
     }
   }
   ```

3. In `lib/main.dart`, add the import:

   ```dart
   import 'core/services/changelog_service.dart';
   ```

4. In `_MyAppState` (`lib/main.dart`), call the check once after the first
   frame. Add this method and the callback:

   ```dart
   // in _MyAppState
   Future<void> _maybeShowChangelog() async {
     try {
       final unseen = await ChangelogService.unseen();
       if (unseen == null || !mounted) return;
       final BuildContext? ctx = rootNavigatorKey.currentContext;
       if (ctx == null) return;

       await showDialog<void>(
         context: ctx,
         builder: (dialogContext) => AlertDialog(
           title: const Text("What's new"),
           content: SingleChildScrollView(
             child: Column(
               mainAxisSize: MainAxisSize.min,
               crossAxisAlignment: CrossAxisAlignment.start,
               children: [
                 for (final String change in unseen.changes)
                   Padding(
                     padding: const EdgeInsets.only(bottom: 10),
                     child: Text('• $change'),
                   ),
               ],
             ),
           ),
           actions: [
             TextButton(
               onPressed: () => Navigator.pop(dialogContext),
               child: const Text('Got it'),
             ),
           ],
         ),
       );

       await ChangelogService.markSeen(unseen.currentVersion);
     } catch (_) {
       // Never block app start on the changelog.
     }
   }
   ```

   and inside the existing `initState()`, after the `try { ... } catch (_) {}`
   block for auth:

   ```dart
   WidgetsBinding.instance.addPostFrameCallback((_) {
     _maybeShowChangelog();
   });
   ```

5. From now on, every release bumps `version:` in `pubspec.yaml` and adds a
   matching key to `_changelog` in `changelog_service.dart`.

## Check it

`flutter analyze lib/main.dart lib/core/services/changelog_service.dart` exits clean.
`grep -c "ChangelogService.unseen" lib/main.dart` → 1.
`grep -c "pub_semver" pubspec.yaml` → 1.
`grep -c "package_info_plus" pubspec.yaml` → 1.

## Don't touch

- `lib/features/settings/presentation/screens/settings_screen.dart` — no settings entry is needed; the list shows by itself.
- No analytics, no remote config.

## STOP if

- `pub add` fails (no network or version conflict).
- The code at any location in "Where" doesn't match the quoted excerpt.
- A check fails twice.

## When you're done

Tell the developer, in two or three sentences, what's different in the app
now and one place to open to see it. Not a list of files, the steps already
have those.
