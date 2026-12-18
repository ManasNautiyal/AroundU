import 'dart:async';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:geolocator/geolocator.dart';

import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../chat/presentation/controllers/proximity_rooms_controller.dart';
import '../../../chat/presentation/widgets/create_room_sheet.dart';
import '../../../connections/presentation/screens/main_layout.dart';
import '../../data/models/nearby_user.dart';
import '../../data/repositories/discovery_repository.dart';
import '../../data/repositories/user_repository.dart';
import '../controllers/discovery_providers.dart';
import '../widgets/profile_reel_page.dart';

/// Discover / Radar screen: full-height vertical paging between nearby
/// people; inside each profile, panels swipe horizontally
/// (Photo → About → Interests → posts) under a fixed name/age header,
/// with Like / Text / More in a bottom bar. See ProfileReelPage.
class RadarScreen extends ConsumerStatefulWidget {
  const RadarScreen({super.key});

  @override
  ConsumerState<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends ConsumerState<RadarScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final PageController _verticalPageController;
  late final AnimationController _pulseController;
  int _currentProfileIndex = 0;
  bool _isGrantingPermission = false;
  String? _cachedForUserId;
  List<NearbyUser>? _cachedNearbyUsers;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _verticalPageController = PageController();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _verticalPageController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final currentUserId =
          ref.read(authRepositoryProvider).currentUser?.uid ?? '';
      if (currentUserId.isNotEmpty) {
        unawaited(_handleAppResumed(currentUserId));
      }
    }
  }

  /// Checks if location permissions just became valid (e.g. after returning from
  /// device settings) or if discovery was stuck in an error state, without
  /// wiping loaded nearby profiles back to the scanning screen.
  Future<void> _handleAppResumed(String currentUserId) async {
    try {
      final locService = ref.read(locationServiceProvider);
      final isEnabled = await locService.isLocationServiceEnabled();
      final perm = isEnabled
          ? await locService.checkPermission()
          : LocationPermission.denied;
      final isOkNow =
          isEnabled &&
          (perm == LocationPermission.always ||
              perm == LocationPermission.whileInUse);

      if (!mounted) return;
      final wasOk = ref
          .read(locationPermissionAndServiceStatusProvider)
          .valueOrNull;
      final currentNearby = ref.read(
        nearbyUsersProvider(currentUserId: currentUserId),
      );

      // Only trigger full recovery if permission status flipped or discovery errored.
      // Normal foreground resumes are already refreshed silently in background by
      // lifecyclePollingStream's own AppLifecycleListener without resetting UI.
      if (wasOk != null && wasOk != isOkNow) {
        ref.invalidate(locationPermissionAndServiceStatusProvider);
        ref.invalidate(userPositionProvider);
      } else if (isOkNow && currentNearby.hasError) {
        await _refreshDiscovery(currentUserId, resetPage: false);
      }
    } catch (_) {}
  }

  Future<void> _refreshDiscovery(
    String currentUserId, {
    bool resetPage = true,
  }) async {
    if (resetPage) {
      if (_verticalPageController.hasClients) {
        _verticalPageController.jumpToPage(0);
      }
      if (mounted) {
        setState(() {
          _currentProfileIndex = 0;
        });
      }
    }

    // Fetch latest GPS; avoid invalidating healthy permission/position providers
    // so cached profiles remain visible while updates run silently.
    try {
      final locService = ref.read(locationServiceProvider);
      final isEnabled = await locService.isLocationServiceEnabled();
      final perm = isEnabled
          ? await locService.checkPermission()
          : LocationPermission.denied;
      final isOkNow =
          isEnabled &&
          (perm == LocationPermission.always ||
              perm == LocationPermission.whileInUse);

      if (isOkNow) {
        if (ref.read(locationPermissionAndServiceStatusProvider).valueOrNull !=
            true) {
          ref.invalidate(locationPermissionAndServiceStatusProvider);
        }
        Position? pos;
        try {
          pos = await locService.getCurrentPosition().timeout(
            const Duration(seconds: 6),
          );
        } catch (_) {
          pos = await locService.getLastKnownPosition();
        }
        if (!mounted) return;

        if (pos != null) {
          final prevCenter = ref.read(geoQueryCenterProvider);
          final movedMeters = prevCenter == null
              ? double.infinity
              : Geolocator.distanceBetween(
                  prevCenter.latitude,
                  prevCenter.longitude,
                  pos.latitude,
                  pos.longitude,
                );
          if (prevCenter == null || movedMeters > 200.0) {
            ref.read(geoQueryCenterProvider.notifier).setCenter(pos);
          } else {
            ref.invalidate(
              rawNearbyUsersProvider(currentUserId: currentUserId),
            );
          }
          if (movedMeters >= 50.0 && !ref.read(ghostModeControllerProvider)) {
            await ref
                .read(discoveryRepositoryProvider)
                .updateUserLocation(
                  uid: currentUserId,
                  latitude: pos.latitude,
                  longitude: pos.longitude,
                );
            if (!mounted) return;
            if (ref.read(currentUserModelProvider).valueOrNull?.location ==
                null) {
              ref.invalidate(currentUserModelProvider);
            }
          }
        } else {
          if (ref.read(userPositionProvider).hasError ||
              !ref.read(userPositionProvider).hasValue) {
            ref.invalidate(userPositionProvider);
          }
          ref.invalidate(rawNearbyUsersProvider(currentUserId: currentUserId));
        }
      } else {
        ref.invalidate(locationPermissionAndServiceStatusProvider);
        ref.invalidate(userPositionProvider);
        ref.invalidate(geoQueryCenterProvider);
        ref.invalidate(rawNearbyUsersProvider(currentUserId: currentUserId));
      }
    } catch (_) {
      if (ref.read(userPositionProvider).hasError ||
          !ref.read(userPositionProvider).hasValue) {
        ref.invalidate(userPositionProvider);
      }
      ref.invalidate(rawNearbyUsersProvider(currentUserId: currentUserId));
    }
  }

  void _precacheNextProfile(int currentIndex, List<dynamic> users) {
    if (currentIndex + 1 < users.length) {
      // Only precache the primary photo for the immediate next card; secondary posts load on horizontal swipe.
      final nextPhoto = users[currentIndex + 1].user.profilePicture as String;
      if (nextPhoto.trim().isNotEmpty) {
        precacheUserImages(context, [nextPhoto]);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId =
        ref.watch(authRepositoryProvider).currentUser?.uid ?? '';

    if (currentUserId.isEmpty) {
      return AppTheme.ensureForuiTheme(
        context,
        FScaffold(
          scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
          childPad: false,
          child: const AroundUEmptyState(
            icon: FLucideIcons.radar,
            title: 'Discover Nearby',
            description: 'Please sign in to discover people nearby.',
          ),
        ),
      );
    }

    if (_cachedForUserId != currentUserId) {
      _cachedForUserId = currentUserId;
      _cachedNearbyUsers = null;
    }

    final nearbyUsersAsync = ref.watch(
      nearbyUsersProvider(currentUserId: currentUserId),
    );
    final isGhostMode = ref.watch(ghostModeControllerProvider);

    Widget buildProfileFeed(List<NearbyUser> users) {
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

      // Warm up cache for the next profile after the currently active page
      final precacheIdx = _currentProfileIndex.clamp(0, users.length - 1);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && users.length > precacheIdx + 1) {
          _precacheNextProfile(precacheIdx, users);
        }
      });

      return RefreshIndicator(
        color: AppTheme.textPrimaryColor(context),
        backgroundColor: AppTheme.cardBackgroundColor(context),
        onRefresh: () async {
          await _refreshDiscovery(currentUserId, resetPage: false);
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
              // Clear this screen's floating “Discover” header overlay.
              topOffset: MediaQuery.of(context).padding.top + 56,
            );
          },
        ),
      );
    }

    final screenSize = MediaQuery.sizeOf(context);
    final isDesktop = screenSize.width >= 768;

    final stackContent = Stack(
      children: [
        // ── Main Content ──────────────────────────────────────────
        nearbyUsersAsync.when(
          skipLoadingOnRefresh: true,
          loading: () {
            final cached = _cachedNearbyUsers;
            if (cached != null) {
              return buildProfileFeed(cached);
            }
            return _buildLoadingState();
          },
          error: (err, stack) {
            final cached = _cachedNearbyUsers;
            if (cached != null && cached.isNotEmpty) {
              return buildProfileFeed(cached);
            }
            return _buildLocationErrorWidget(err, currentUserId);
          },
          data: (users) {
            _cachedNearbyUsers = users;
            return buildProfileFeed(users);
          },
        ),

        // ── Minimalist Floating Header Overlay ────────────────────
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 1),
                      Text(
                        'Discover',
                        style: AppTheme.sora(
                          color: AppTheme.textPrimaryColor(context),
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (isGhostMode)
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Tooltip(
                              message:
                                  'Undercover is on. Tap Go Visible to appear nearby.',
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                 decoration: BoxDecoration(
                                   color: AppTheme.cardBackgroundColor(context).withValues(
                                     alpha: 0.9,
                                   ),
                                   borderRadius: BorderRadius.circular(
                                     AppTheme.radiusFull,
                                   ),
                                   border: Border.all(
                                     color: AppTheme.warningAmber.withValues(
                                       alpha: 0.48,
                                     ),
                                     width: 0.9,
                                   ),
                                 ),
                                 child: FittedBox(
                                   fit: BoxFit.scaleDown,
                                   alignment: Alignment.centerRight,
                                   child: Row(
                                     mainAxisSize: MainAxisSize.min,
                                     children: [
                                       const Icon(
                                         FLucideIcons.eyeOff,
                                         color: AppTheme.warningAmber,
                                         size: 13,
                                       ),
                                       const SizedBox(width: 5),
                                       Text(
                                         'Undercover',
                                         maxLines: 1,
                                         style: AppTheme.sora(
                                           color: AppTheme.textPrimaryColor(context),
                                           fontSize: 11,
                                           fontWeight: FontWeight.w600,
                                         ),
                                       ),
                                       Container(
                                         margin: const EdgeInsets.symmetric(
                                           horizontal: 7,
                                         ),
                                         width: 1,
                                         height: 11,
                                         color: AppTheme.borderColor(context),
                                       ),
                                       AroundUPressScale(
                                         enableHaptics: true,
                                         onTap: () async {
                                           try {
                                             await ref
                                                 .read(
                                                   ghostModeControllerProvider
                                                       .notifier,
                                                 )
                                                 .setGhostMode(false);
                                             if (context.mounted) {
                                               AppFeedback.showSuccess(
                                                 context,
                                                 'Undercover off. You are now visible nearby.',
                                               );
                                             }
                                           } catch (_) {
                                             if (context.mounted) {
                                               AppFeedback.showError(
                                                 context,
                                                 'Could not update visibility right now.',
                                               );
                                             }
                                           }
                                         },
                                         child: Padding(
                                           padding: const EdgeInsets.symmetric(
                                             vertical: 1,
                                           ),
                                           child: Text(
                                             'Go Visible',
                                             style: AppTheme.sora(
                                               color: Theme.of(context).brightness == Brightness.light
                                                   ? const Color(0xFFB45309) // darker amber for light theme
                                                   : AppTheme.warningAmber,
                                               fontSize: 11,
                                               fontWeight: FontWeight.w700,
                                             ),
                                           ),
                                         ),
                                       ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        const Spacer(),
                      const SizedBox(width: 8),
                       // Proximity room shortcut
                       Tooltip(
                         message: 'Create Chat Room',
                         child: AroundUPressScale(
                           enableHaptics: true,
                           child: FButton.icon(
                             variant: .secondary,
                             size: .sm,
                             onPress: () {
                               showAroundUModalSheet(
                                 context: context,
                                 maxWidth: 480,
                                 builder: (context) => const CreateRoomSheet(),
                               );
                             },
child: Icon(
                                FLucideIcons.plus,
                                color: AppTheme.textPrimaryColor(context),
                                size: 17,
                              ),
                           ),
                         ),
                       ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    // ── Desktop Site Experience ──────────────────────────────────────────────
    final users =
        nearbyUsersAsync.valueOrNull ?? _cachedNearbyUsers ?? const [];
    final totalUsers = users.length;
    final currentIndex = totalUsers > 0
        ? _currentProfileIndex.clamp(0, totalUsers - 1)
        : 0;
    final hasPreviousProfile = totalUsers > 1 && currentIndex > 0;
    final hasNextProfile = totalUsers > 1 && currentIndex < totalUsers - 1;

    if (isDesktop) {
      return AppTheme.ensureForuiTheme(
        context,
        FScaffold(
          scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
          childPad: false,
          child: Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (!(ModalRoute.of(context)?.isCurrent ?? false)) {
                return KeyEventResult.ignored;
              }
              final focusScope = FocusManager.instance.primaryFocus;
              if (focusScope?.context?.widget is EditableText) {
                return KeyEventResult.ignored;
              }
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
                  if (_verticalPageController.hasClients &&
                      hasPreviousProfile) {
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
                            color: AppTheme.cardBackgroundColor(context),
                            borderRadius: BorderRadius.circular(AppTheme.radiusXl),
                            border: Border.all(
                              color: AppTheme.borderColor(context),
                              width: 0.9,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.scrimColor(context),
                                blurRadius: 20,
                                offset: const Offset(0, 6),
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
                            Tooltip(
                              message: 'Previous Profile',
                              child: AroundUPressScale(
                                enableHaptics: true,
                                child: FButton.icon(
                                  variant: .secondary,
                                  size: .lg,
                                  onPress: () {
                                    if (_verticalPageController.hasClients) {
                                      _verticalPageController.previousPage(
                                        duration: const Duration(
                                          milliseconds: 300,
                                        ),
                                        curve: Curves.easeInOut,
                                      );
                                    }
                                  },
                                  child: const Icon(
                                    FLucideIcons.chevronUp,
                                    size: 22,
                                  ),
                                ),
                              ),
                            ),
                          if (hasPreviousProfile && hasNextProfile)
                            const SizedBox(height: 14),
                          if (hasNextProfile)
                            Tooltip(
                              message: 'Next Profile',
                              child: AroundUPressScale(
                                enableHaptics: true,
                                child: FButton.icon(
                                  variant: .secondary,
                                  size: .lg,
                                  onPress: () {
                                    if (_verticalPageController.hasClients) {
                                      _verticalPageController.nextPage(
                                        duration: const Duration(
                                          milliseconds: 300,
                                        ),
                                        curve: Curves.easeInOut,
                                      );
                                    }
                                  },
                                  child: const Icon(
                                    FLucideIcons.chevronDown,
                                    size: 22,
                                  ),
                                ),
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
        ),
      );
    }

    // ── Mobile Phone App Experience ──────────────────────────────────────────
    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
        childPad: false,
        child: stackContent,
      ),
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
          SizedBox(
            width: 112,
            height: 112,
            child: AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                final t = _pulseController.value;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Opacity(
                      opacity: (1.0 - t).clamp(0.0, 1.0) * 0.45,
                      child: Transform.scale(
                        scale: 0.55 + t * 0.6,
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppTheme.borderColor(context).withValues(alpha: 0.5),
                              width: 1.2,
                            ),
                          ),
                        ),
                      ),
                    ),
                    child!,
                  ],
                );
              },
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.componentSurfaceColor(context),
                  border: Border.all(color: AppTheme.borderColor(context), width: 1.0),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    FCircularProgress(size: .lg),
                    Icon(FLucideIcons.radar, color: AppTheme.textPrimaryColor(context), size: 18),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Scanning for people nearby',
            style: AppTheme.sora(
              color: AppTheme.textPrimaryColor(context),
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Finding people in your vicinity',
            style: AppTheme.sora(color: AppTheme.textSecondaryColor(context), fontSize: 13),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Empty State (No users within 500m)
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildEmptyState(String currentUserId) {
    final nearbyRooms =
        ref.watch(proximityRoomsProvider).valueOrNull ?? const [];

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.cardBackgroundColor(context),
                    border: Border.all(color: AppTheme.borderColor(context), width: 0.9),
                  ),
                  child: Icon(
                    FLucideIcons.radar,
                    size: 28,
                    color: AppTheme.textSecondaryColor(context),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'No one in range right now',
                  style: AppTheme.sora(
                    color: AppTheme.textPrimaryColor(context),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Nobody is nearby right now. Start a room or scan again later.',
                  textAlign: TextAlign.center,
                  style: AppTheme.sora(
                    color: AppTheme.textSecondaryColor(context),
                    fontSize: 13.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 22),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    AroundUPressScale(
                      enableHaptics: true,
                      child: FButton(
                        variant: .primary,
                        mainAxisSize: .min,
                        prefix: const Icon(FLucideIcons.plus, size: 16),
                        onPress: () {
                          showAroundUModalSheet(
                            context: context,
                            maxWidth: 480,
                            builder: (context) => const CreateRoomSheet(),
                          );
                        },
                        child: const Text('Create Room'),
                      ),
                    ),
                    if (nearbyRooms.isNotEmpty)
                      AroundUPressScale(
                        enableHaptics: true,
                        child: FButton(
                          variant: .outline,
                          mainAxisSize: .min,
                          prefix: const Icon(
                            FLucideIcons.messagesSquare,
                            size: 16,
                          ),
                          onPress: () {
                            ref.read(mainNavTabProvider.notifier).setTab(1);
                          },
                          child: Text('Browse Rooms (${nearbyRooms.length})'),
                        ),
                      ),
                    AroundUPressScale(
                      enableHaptics: true,
                      child: FButton(
                        variant: .secondary,
                        mainAxisSize: .min,
                        prefix: const Icon(FLucideIcons.refreshCw, size: 16),
                        onPress: () => _refreshDiscovery(currentUserId),
                        child: const Text('Scan Again'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Location Error Handling
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildLocationErrorWidget(dynamic err, String currentUserId) {
    final errStr = err.toString();
    final isPermissionDenied =
        errStr.contains('permission') || errStr.contains('Permission');
    final isServiceDisabled =
        errStr.contains('disabled') || errStr.contains('Disabled');

    IconData iconData = FLucideIcons.mapPinOff;
    String title = 'Location Error';
    String description = 'Turn on location and try again.';
    String primaryBtnLabel = 'Retry';
    VoidCallback primaryBtnAction = () => _refreshDiscovery(currentUserId);
    Widget? secondaryBtn;

    if (isPermissionDenied) {
      iconData = FLucideIcons.shieldAlert;
      title = 'Location Access Required';
      description = 'Allow location access to see people around you.';
      primaryBtnLabel = 'Grant Permission';
      primaryBtnAction = () async {
        if (_isGrantingPermission) return;
        setState(() => _isGrantingPermission = true);

        try {
          final locService = ref.read(locationServiceProvider);

          // 1. Check if device location service is enabled
          final serviceEnabled = await locService.isLocationServiceEnabled();
          if (!serviceEnabled) {
            await Geolocator.openLocationSettings();
            if (mounted) {
              await _refreshDiscovery(currentUserId);
            }
            return;
          }

          // 2. Check current permission status
          var permission = await locService.checkPermission();
          if (permission == LocationPermission.denied) {
            permission = await locService.requestPermission();
          }

          if (permission == LocationPermission.deniedForever) {
            await Geolocator.openAppSettings();
            if (mounted) {
              await _refreshDiscovery(currentUserId);
            }
          } else if (permission == LocationPermission.always ||
              permission == LocationPermission.whileInUse) {
            await _refreshDiscovery(currentUserId);
          } else {
            if (mounted) {
              AppFeedback.showInfo(
                context,
                'Location access is required to find people near you.',
              );
            }
          }
        } catch (_) {
          await Geolocator.openAppSettings();
          if (mounted) {
            await _refreshDiscovery(currentUserId);
          }
        } finally {
          if (mounted) {
            setState(() => _isGrantingPermission = false);
          }
        }
      };
      secondaryBtn = FButton(
        variant: .ghost,
        onPress: () async {
          await Geolocator.openAppSettings();
          if (mounted) {
            await _refreshDiscovery(currentUserId);
          }
        },
        child: Text(
          'Open App Settings',
          style: AppTheme.sora(
            color: AppTheme.textSecondaryColor(context),
            fontWeight: FontWeight.w500,
          ),
        ),
      );
    } else if (isServiceDisabled) {
      iconData = FLucideIcons.locateOff;
      title = 'Location Services Disabled';
      description = 'Turn on location services to find people nearby.';
      primaryBtnLabel = 'Open Location Settings';
      primaryBtnAction = () async {
        if (_isGrantingPermission) return;
        setState(() => _isGrantingPermission = true);
        try {
          await Geolocator.openLocationSettings();
          if (mounted) {
            await _refreshDiscovery(currentUserId);
          }
        } finally {
          if (mounted) {
            setState(() => _isGrantingPermission = false);
          }
        }
      };
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: AppTheme.cardBackgroundColor(context),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppTheme.borderColor(context),
                        width: 0.9,
                      ),
                    ),
                    child: Icon(iconData, size: 28, color: AppTheme.textPrimaryColor(context)),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: AppTheme.sora(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimaryColor(context),
                    fontSize: 18,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  description,
                  textAlign: TextAlign.center,
style: AppTheme.sora(
                    color: AppTheme.textSecondaryColor(context),
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 22),
                AroundUPressScale(
                  enableHaptics: true,
                  child: FButton(
                    variant: .primary,
                    onPress: _isGrantingPermission ? null : primaryBtnAction,
                    prefix: _isGrantingPermission
                        ? const FCircularProgress(size: .sm)
                        : null,
                    child: Text(
                      _isGrantingPermission ? 'Checking...' : primaryBtnLabel,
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
        ),
      ),
    );
  }
}


