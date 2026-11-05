import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../discovery/presentation/screens/radar_screen.dart';
import '../../presentation/screens/inbox_screen.dart';
import '../../../settings/presentation/screens/settings_screen.dart';
import '../../data/models/interaction_model.dart';
import '../../data/repositories/interaction_repository.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../widgets/match_overlay.dart';
import '../../../chat/presentation/screens/chat_screen.dart';

class MainLayout extends ConsumerStatefulWidget {
  const MainLayout({super.key});

  @override
  ConsumerState<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends ConsumerState<MainLayout> {
  int _currentIndex = 0;
  Set<String> _knownMatchIds = {};
  bool _isFirstMatchesLoad = true;

  final List<Widget> _tabs = const [
    RadarScreen(),
    InboxScreen(selectedTabOverride: 0),
    InboxScreen(selectedTabOverride: 1),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(authRepositoryProvider).currentUser;
    if (currentUser != null) {
      ref.listen<AsyncValue<List<MatchModel>>>(
        matchesStreamProvider(currentUserId: currentUser.uid),
        (previous, next) {
          final matches = next.valueOrNull ?? [];
          if (_isFirstMatchesLoad) {
            _knownMatchIds = matches.map((e) => e.id).toSet();
            _isFirstMatchesLoad = false;
          } else {
            final newMatches = matches
                .where((m) => !_knownMatchIds.contains(m.id))
                .toList();
            for (final m in newMatches) {
              _knownMatchIds.add(m.id);
              _handleNewMatch(m, currentUser.uid);
            }
          }
        },
      );
    }

    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: _tabs),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Subtle top divider for premium separation
          Container(height: 0.5, color: Colors.white.withValues(alpha: 0.08)),
          NavigationBar(
            selectedIndex: _currentIndex,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
            onDestinationSelected: (index) {
              setState(() {
                _currentIndex = index;
              });
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore_rounded),
                label: '',
              ),
              NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline_rounded),
                selectedIcon: Icon(Icons.chat_bubble_rounded),
                label: '',
              ),
              NavigationDestination(
                icon: Icon(Icons.favorite_outline_rounded),
                selectedIcon: Icon(Icons.favorite_rounded),
                label: '',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: '',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _handleNewMatch(MatchModel match, String currentUserId) async {
    final otherUserId = match.userIds.firstWhere(
      (id) => id != currentUserId,
      orElse: () => '',
    );
    if (otherUserId.isEmpty) return;

    final userRepo = ref.read(userRepositoryProvider);
    final matchedUser = await userRepo.getUserProfile(otherUserId);

    if (matchedUser != null && mounted) {
      MatchOverlay.show(
        context: context,
        matchedUser: matchedUser,
        onSendMessage: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  ChatScreen(matchId: match.id, targetUser: matchedUser),
            ),
          );
        },
        onKeepLooking: () {},
      );
    }
  }
}
