import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../chat/presentation/widgets/create_room_sheet.dart';
import '../../data/repositories/discovery_repository.dart';
import '../widgets/profile_reel_page.dart';

/// Discover / Radar screen redesigned as full-screen scrolling Reels / Shorts.
///
/// • Search bar removed.
/// • Distance filter removed (fixed to 500m).
/// • Vertical scroll (up/down) to browse nearby profiles.
/// • Horizontal swipe (left/right) inside each profile to view their posts/photos.
/// • Right-side action bar with Reels-style Like, Text/Chat, and More options.
class RadarScreen extends ConsumerStatefulWidget {
  const RadarScreen({super.key});

  @override
  ConsumerState<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends ConsumerState<RadarScreen>
    with SingleTickerProviderStateMixin {
  late final PageController _verticalPageController;
  late final AnimationController _pulseController;
  int _currentProfileIndex = 0;

  @override
  void initState() {
    super.initState();
    _verticalPageController = PageController();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    _verticalPageController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  void _refreshDiscovery(String currentUserId) {
    if (_verticalPageController.hasClients) {
      _verticalPageController.jumpToPage(0);
    }
    if (mounted) {
      setState(() {
        _currentProfileIndex = 0;
      });
    }
    ref.invalidate(locationPermissionAndServiceStatusProvider);
    ref.invalidate(userPositionProvider);
    ref.invalidate(geoQueryCenterProvider);
    ref.invalidate(rawNearbyUsersProvider(currentUserId: currentUserId));
    ref.invalidate(nearbyUsersProvider(currentUserId: currentUserId));
  }

  void _precacheNextProfile(int currentIndex, List<dynamic> users) {
    if (currentIndex + 1 < users.length) {
      final nextUser = users[currentIndex + 1].user;
      precacheUserImages(context, [
        nextUser.profilePicture,
        ...nextUser.posts,
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';

    if (currentUserId.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Text(
            'Please sign in to discover people nearby.',
            style: GoogleFonts.inter(color: AppTheme.textSecondary),
          ),
        ),
      );
    }

    final nearbyUsersAsync = ref.watch(
      nearbyUsersProvider(currentUserId: currentUserId),
    );

    final screenSize = MediaQuery.sizeOf(context);
    final isDesktop = screenSize.width >= 768;

    final stackContent = Stack(
      children: [
        // ── Main Content ──────────────────────────────────────────
        nearbyUsersAsync.when(
          loading: () => _buildLoadingState(),
          error: (err, stack) => _buildLocationErrorWidget(
            err,
            theme,
            currentUserId,
          ),
          data: (users) {
            if (users.isEmpty) {
              return _buildEmptyState(currentUserId);
            }

            // Clamp current index if users left range or were blocked (M-08)
            if (_currentProfileIndex >= users.length) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && users.isNotEmpty) {
                  final clamped = users.length - 1;
                  setState(() => _currentProfileIndex = clamped);
                  if (_verticalPageController.hasClients) {
                    _verticalPageController.jumpToPage(clamped);
                  }
                }
              });
            }

            // Warm up cache for the 2nd profile if first opening
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && users.length > 1) {
                _precacheNextProfile(0, users);
              }
            });

            return RefreshIndicator(
              color: Colors.white,
              backgroundColor: AppTheme.darkGray,
              onRefresh: () async {
                _refreshDiscovery(currentUserId);
                await Future.delayed(const Duration(milliseconds: 600));
              },
              child: PageView.builder(
                controller: _verticalPageController,
                scrollDirection: Axis.vertical,
                physics: const AlwaysScrollableScrollPhysics(
                  parent: ClampingScrollPhysics(),
                ),
                itemCount: users.length,
                onPageChanged: (idx) {
                  HapticFeedback.selectionClick();
                  _precacheNextProfile(idx, users);
                  if (_currentProfileIndex != idx) {
                    setState(() {
                      _currentProfileIndex = idx;
                    });
                  }
                },
                itemBuilder: (context, index) {
                  return ProfileReelPage(
                    key: ValueKey(users[index].user.uid),
                    nearbyUser: users[index],
                  );
                },
              ),
            );
          },
        ),

        // ── Minimalist Floating Header Overlay ────────────────────
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              child: Row(
                children: [
                  const SizedBox(width: 1),
                  Text(
                    'Discover',
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      shadows: const [
                        Shadow(
                          blurRadius: 8,
                          color: Colors.black,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  // Proximity room FAB shortcut
                  GestureDetector(
                    onTap: () {
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (context) => const CreateRoomSheet(),
                      );
                    },
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black.withValues(alpha: 0.5),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.15),
                          width: 0.8,
                        ),
                      ),
                      child: const Icon(
                        Icons.add_rounded,
                        color: Colors.white,
                        size: 19,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    // ── Desktop Site Experience ──────────────────────────────────────────────
    final users = nearbyUsersAsync.valueOrNull ?? [];
    final totalUsers = users.length;
    final currentIndex = totalUsers > 0
        ? _currentProfileIndex.clamp(0, totalUsers - 1)
        : 0;
    final hasPreviousProfile = totalUsers > 1 && currentIndex > 0;
    final hasNextProfile = totalUsers > 1 && currentIndex < totalUsers - 1;

    if (isDesktop) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent) {
              if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                  event.logicalKey == LogicalKeyboardKey.pageDown ||
                  event.logicalKey == LogicalKeyboardKey.keyS ||
                  event.logicalKey == LogicalKeyboardKey.keyJ) {
                if (_verticalPageController.hasClients && hasNextProfile) {
                  _verticalPageController.nextPage(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                  );
                  return KeyEventResult.handled;
                }
              } else if (event.logicalKey == LogicalKeyboardKey.arrowUp ||
                  event.logicalKey == LogicalKeyboardKey.pageUp ||
                  event.logicalKey == LogicalKeyboardKey.keyW ||
                  event.logicalKey == LogicalKeyboardKey.keyK) {
                if (_verticalPageController.hasClients && hasPreviousProfile) {
                  _verticalPageController.previousPage(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                  );
                  return KeyEventResult.handled;
                }
              }
            }
            return KeyEventResult.ignored;
          },
          child: Center(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Balancer for true center when controls are visible
                if (hasPreviousProfile || hasNextProfile)
                  const SizedBox(width: 72),
                // Centered Discovery Reel Stage
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 440,
                    maxHeight: min(screenSize.height - 36, 840),
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: AppTheme.borderGray,
                        width: 0.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.8),
                          blurRadius: 35,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: stackContent,
                  ),
                ),
                if (hasPreviousProfile || hasNextProfile) ...[
                  const SizedBox(width: 20),
                  // Desktop Up/Down Navigation Controls
                  SizedBox(
                    width: 56,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (hasPreviousProfile)
                          IconButton.filled(
                            onPressed: () {
                              if (_verticalPageController.hasClients) {
                                _verticalPageController.previousPage(
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeInOut,
                                );
                              }
                            },
                            icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 28),
                            style: IconButton.styleFrom(
                              backgroundColor: AppTheme.darkGray,
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
                              padding: const EdgeInsets.all(12),
                            ),
                            tooltip: 'Previous Profile (Up Arrow)',
                          ),
                        if (hasPreviousProfile && hasNextProfile)
                          const SizedBox(height: 14),
                        if (hasNextProfile)
                          IconButton.filled(
                            onPressed: () {
                              if (_verticalPageController.hasClients) {
                                _verticalPageController.nextPage(
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeInOut,
                                );
                              }
                            },
                            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 28),
                            style: IconButton.styleFrom(
                              backgroundColor: AppTheme.darkGray,
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
                              padding: const EdgeInsets.all(12),
                            ),
                            tooltip: 'Next Profile (Down Arrow)',
                          ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppTheme.darkGray,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppTheme.borderGray, width: 0.8),
                          ),
                          child: Column(
                            children: [
                              Text(
                                'KEYS',
                                style: GoogleFonts.inter(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textTertiary,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '↑ / ↓\nscroll\n\n← / →\nphotos',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.inter(
                                  fontSize: 10,
                                  color: AppTheme.textSecondary,
                                  height: 1.25,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    // ── Mobile Phone App Experience ──────────────────────────────────────────
    return Scaffold(
      backgroundColor: Colors.black,
      body: stackContent,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Loading State
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildLoadingState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, child) {
              return Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(
                    alpha: 0.05 + 0.1 * _pulseController.value,
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(
                      alpha: 0.3 * (1.0 - _pulseController.value),
                    ),
                    width: 1.5,
                  ),
                ),
                child: const Center(
                  child: Icon(
                    Icons.radar_rounded,
                    color: Colors.white70,
                    size: 32,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          Text(
            'Scanning 500m around you...',
            style: GoogleFonts.inter(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Finding people nearby',
            style: GoogleFonts.inter(
              color: AppTheme.textSecondary,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Empty State (No users within 500m)
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildEmptyState(String currentUserId) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.darkGray,
                border: Border.all(color: AppTheme.borderGray, width: 0.8),
              ),
              child: const Icon(
                Icons.radar_rounded,
                size: 48,
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Quiet around here right now ☕',
              style: GoogleFonts.inter(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              'Nobody is within 500 meters at this moment. Take a stroll to your favorite local spot, or create a chat room to connect with people nearby!',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 13.5,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (context) => const CreateRoomSheet(),
                    );
                  },
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(
                    'Create Room',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => _refreshDiscovery(currentUserId),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(
                    'Scan Again',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w500,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Location Error Handling
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildLocationErrorWidget(
    dynamic err,
    ThemeData theme,
    String currentUserId,
  ) {
    final errStr = err.toString();
    final isPermissionDenied =
        errStr.contains('permission') || errStr.contains('Permission');
    final isServiceDisabled =
        errStr.contains('disabled') || errStr.contains('Disabled');

    IconData iconData = Icons.location_off_rounded;
    String title = 'Location Error';
    String description =
        "We couldn't find people nearby right now. Please make sure your location is turned on and try again.";
    String primaryBtnLabel = 'Retry';
    VoidCallback primaryBtnAction = () => _refreshDiscovery(currentUserId);
    Widget? secondaryBtn;

    if (isPermissionDenied) {
      iconData = Icons.security_rounded;
      title = 'Location Access Required';
      description =
          'AroundU uses precise location to discover people within 500m of you.';
      primaryBtnLabel = 'Grant Permission';
      primaryBtnAction = () async {
        try {
          final locService = ref.read(locationServiceProvider);
          final permission = await locService.requestPermission();
          if (permission == LocationPermission.deniedForever ||
              permission == LocationPermission.denied) {
            await Geolocator.openAppSettings();
          } else {
            _refreshDiscovery(currentUserId);
          }
        } catch (_) {
          await Geolocator.openAppSettings();
        }
      };
      secondaryBtn = TextButton(
        onPressed: () async {
          await Geolocator.openAppSettings();
        },
        child: Text(
          'Open App Settings',
          style: GoogleFonts.inter(
            color: AppTheme.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
    } else if (isServiceDisabled) {
      iconData = Icons.gps_off_rounded;
      title = 'Location Services Disabled';
      description =
          'Your device GPS or location services are turned off. Please turn them on to start scanning.';
      primaryBtnLabel = 'Open Location Settings';
      primaryBtnAction = () async {
        await Geolocator.openLocationSettings();
      };
    }

    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.all(28),
        decoration: AppDecorations.card(borderRadius: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: AppTheme.subtleGray,
                shape: BoxShape.circle,
              ),
              child: Icon(iconData, size: 36, color: Colors.white),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                color: Colors.white,
                fontSize: 18,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              description,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              style: AppButtons.primary(borderRadius: 16),
              onPressed: primaryBtnAction,
              child: Text(
                primaryBtnLabel,
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
            if (secondaryBtn != null) ...[
              const SizedBox(height: 8),
              secondaryBtn,
            ],
          ],
        ),
      ),
    );
  }
}
