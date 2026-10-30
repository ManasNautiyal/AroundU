import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/nearby_user.dart';
import '../controllers/discovery_providers.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../widgets/profile_reel_page.dart';

class RadarScreen extends ConsumerStatefulWidget {
  const RadarScreen({super.key});

  @override
  ConsumerState<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends ConsumerState<RadarScreen> {
  /// Fixed 500m discovery radius — no user-facing filter.
  static const double _radiusKm = 0.5;

  late final PageController _verticalPageController;

  @override
  void initState() {
    super.initState();
    _verticalPageController = PageController();
  }

  @override
  void dispose() {
    _verticalPageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(authRepositoryProvider).currentUser;
    if (currentUser == null) {
      return const Scaffold(body: Center(child: Text('Not signed in')));
    }

    final nearbyAsync = ref.watch(
      nearbyUsersProvider(radiusKm: _radiusKm),
    );

    return Scaffold(
      extendBody: true,
      extendBodyBehindAppBar: true,
      backgroundColor: AppTheme.black,
      body: nearbyAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        error: (e, _) => _buildErrorState(e),
        data: (users) {
          if (users.isEmpty) return _buildEmptyState();
          return _buildReelView(users);
        },
      ),
    );
  }

  // ── Reels-style vertical PageView ──────────────────────────────────
  Widget _buildReelView(List<NearbyUser> users) {
    return PageView.builder(
      controller: _verticalPageController,
      scrollDirection: Axis.vertical,
      itemCount: users.length,
      onPageChanged: (_) => HapticFeedback.selectionClick(),
      itemBuilder: (context, index) {
        return ProfileReelPage(user: users[index]);
      },
    );
  }

  // ── Empty state ────────────────────────────────────────────────────
  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.explore_off_rounded,
              size: 64,
              color: AppTheme.textSecondary.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 20),
            Text(
              'No one nearby',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'There\'s no one within 500m right now.\nCheck back later!',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    height: 1.6,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Error state ────────────────────────────────────────────────────
  Widget _buildErrorState(Object e) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 48,
              color: AppTheme.textSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              'Something went wrong',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              e.toString(),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
