import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../discovery/data/repositories/discovery_repository.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../controllers/onboarding_providers.dart';

class LocationPermissionScreen extends ConsumerStatefulWidget {
  const LocationPermissionScreen({super.key});

  @override
  ConsumerState<LocationPermissionScreen> createState() =>
      _LocationPermissionScreenState();
}

class _LocationPermissionScreenState
    extends ConsumerState<LocationPermissionScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _pulseController;
  bool _isRequesting = false;
  bool _isAdvancing = false;
  Timer? _pollingTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
    _startPolling();
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      _checkLocationAndAutoAdvance();
    });
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _pulseController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.resumed) {
      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      ref.invalidate(locationPermissionAndServiceStatusProvider);
      _checkLocationAndAutoAdvance();
    }
  }

  Future<void> _checkLocationAndAutoAdvance() async {
    if (!mounted || _isAdvancing) return;
    try {
      final locService = ref.read(locationServiceProvider);
      final serviceEnabled = await locService
          .isLocationServiceEnabled()
          .timeout(const Duration(seconds: 2), onTimeout: () => false);
      if (!serviceEnabled) return;

      final permission = await locService
          .checkPermission()
          .timeout(const Duration(seconds: 2), onTimeout: () => LocationPermission.denied);
      if (permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse) {
        _onPermissionGranted();
      }
    } catch (_) {}
  }

  Future<void> _onPermissionGranted() async {
    if (_isAdvancing) return;
    _isAdvancing = true;
    _pollingTimer?.cancel();
    _pollingTimer = null;

    if (mounted) {
      ref.read(onboardingStepProvider.notifier).setStep(3);
    }
    ref.invalidate(locationPermissionAndServiceStatusProvider);
    ref.invalidate(userPositionProvider);

    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid != null) {
      final locService = ref.read(locationServiceProvider);
      final discoveryRepo = ref.read(discoveryRepositoryProvider);
      unawaited(() async {
        try {
          final pos = await locService
              .getCurrentPosition()
              .timeout(const Duration(seconds: 4));
          await discoveryRepo
              .updateUserLocation(
                uid: uid,
                latitude: pos.latitude,
                longitude: pos.longitude,
              )
              .timeout(const Duration(seconds: 4));
          if (mounted) {
            ref.invalidate(currentUserModelProvider);
          }
        } catch (e) {
          appLog(
            '[LocationPermissionScreen] Initial location update notice: $e',
          );
        }
      }());
    }
  }

  Future<void> _requestLocationPermission() async {
    if (_isRequesting) return;
    setState(() => _isRequesting = true);

    try {
      final locService = ref.read(locationServiceProvider);

      final serviceEnabled = await locService
          .isLocationServiceEnabled()
          .timeout(const Duration(seconds: 3), onTimeout: () => true);
      if (!serviceEnabled) {
        if (mounted) {
          _showLocationServiceDisabledDialog();
        }
        return;
      }

      var permission = await locService
          .checkPermission()
          .timeout(const Duration(seconds: 3), onTimeout: () => LocationPermission.denied);

      if (permission == LocationPermission.denied) {
        permission = await locService.requestPermission();
      }

      if (permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse) {
        await _onPermissionGranted();
      } else if (permission == LocationPermission.deniedForever) {
        if (mounted) {
          _showPermissionDeniedForeverDialog();
        }
      } else {
        if (mounted) {
          _showPermissionDeniedDialog();
        }
      }
    } catch (e) {
      appLog('[LocationPermissionScreen] Error requesting location: $e');
      if (mounted) {
        AppFeedback.showError(
          context,
          'Something went wrong while requesting location access. Please try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRequesting = false);
      }
    }
  }

  Future<void> _showPermissionStatusDialog({
    required String title,
    required String message,
    required String cancelLabel,
    required String primaryLabel,
    required Future<void> Function() onPrimary,
    Future<void> Function()? onCancel,
  }) async {
    final confirmed = await AppDialogs.showConfirmDialog(
      context: context,
      title: title,
      content: message,
      cancelText: cancelLabel,
      confirmText: primaryLabel,
    );
    if (confirmed == true) {
      await onPrimary();
    } else if (confirmed == false && onCancel != null) {
      await onCancel();
    }
  }

  void _showLocationServiceDisabledDialog() {
    _showPermissionStatusDialog(
      title: 'Location Services Disabled',
      message: kIsWeb
          ? 'Location is off in your browser. Allow it in site settings, then tap Check Again.'
          : 'Location Services are turned off on your device. Turn them on to continue.',
      cancelLabel: 'Cancel',
      primaryLabel: kIsWeb ? 'Check Again' : 'Turn On Location',
      onPrimary: () async {
        if (kIsWeb) {
          await _requestLocationPermission();
        } else {
          await Geolocator.openLocationSettings();
        }
      },
    );
  }

  void _showPermissionDeniedForeverDialog() {
    _showPermissionStatusDialog(
      title: 'Permission Permanently Denied',
      message: kIsWeb
          ? 'Location is blocked in your browser. Click the icon in your address bar to allow it, then tap Check Again.'
          : 'Location access is off for AroundU. Allow Location in Settings to continue.',
      cancelLabel: 'Cancel',
      primaryLabel: kIsWeb ? 'Check Again' : 'Open App Settings',
      onPrimary: () async {
        if (kIsWeb) {
          await _requestLocationPermission();
        } else {
          await Geolocator.openAppSettings();
        }
      },
    );
  }

  void _showPermissionDeniedDialog() {
    _showPermissionStatusDialog(
      title: 'Location Access Required',
      message:
          'AroundU needs your approximate location to show people nearby. Turn on Location in Settings.',
      cancelLabel: kIsWeb ? 'Cancel' : 'Open Settings',
      primaryLabel: 'Try Again',
      onCancel: () async {
        if (!kIsWeb) {
          await Geolocator.openAppSettings();
        }
      },
      onPrimary: () async {
        await _requestLocationPermission();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        childPad: false,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: IntrinsicHeight(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24.0,
                          vertical: 20.0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Spacer(),
                            // Pulsing Radar Graphic
                            Center(
                              child: SizedBox(
                                height: 184,
                                width: 184,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    AnimatedBuilder(
                                      animation: _pulseController,
                                      builder: (context, child) {
                                        return Container(
                                          height: 184 * _pulseController.value,
                                          width: 184 * _pulseController.value,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: Colors.white.withValues(
                                                alpha: 0.16 *
                                                    (1 - _pulseController.value),
                                              ),
                                              width: 1,
                                            ),
                                            color: Colors.white.withValues(
                                              alpha: 0.08 *
                                                  (1 - _pulseController.value),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    AnimatedBuilder(
                                      animation: _pulseController,
                                      builder: (context, child) {
                                        final val =
                                            (_pulseController.value + 0.5) % 1.0;
                                        return Container(
                                          height: 184 * val,
                                          width: 184 * val,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.white.withValues(
                                              alpha: 0.12 * (1 - val),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    Container(
                                      height: 76,
                                      width: 76,
                                      decoration: BoxDecoration(
                                        color: AppTheme.darkGray,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppTheme.borderLight,
                                          width: 1.0,
                                        ),
                                      ),
                                      child: const Icon(
                                        FLucideIcons.navigation,
                                        size: 32,
                                        color: AppTheme.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 28),
                            Center(
                              child: AroundUStatusPill(
                                icon: FLucideIcons.shieldCheck,
                                label: 'Approximate proximity only',
                                accentColor: AppTheme.activeGreen,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              'Enable Location',
                              textAlign: TextAlign.center,
                              style: AppTheme.inter(
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                                fontSize: 23,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'AroundU uses your general location to help you meet people nearby. Your exact spot is never shown, and you can turn on Go Undercover anytime.',
                              textAlign: TextAlign.center,
                              style: AppTheme.inter(
                                color: AppTheme.textSecondary,
                                fontSize: 14,
                                height: 1.5,
                              ),
                            ),
                            const Spacer(),
                            const SizedBox(height: 24),
                            FButton(
                              onPress: _isRequesting
                                  ? null
                                  : _requestLocationPermission,
                              prefix: _isRequesting
                                  ? const FCircularProgress(size: .sm)
                                  : const Icon(FLucideIcons.mapPin, size: 18),
                              child: Text(
                                _isRequesting
                                    ? 'Checking Location...'
                                    : 'Enable Location',
                              ),
                            ),
                            const SizedBox(height: 10),
                            FButton(
                              variant: .ghost,
                              onPress: () async {
                                await ref
                                    .read(authRepositoryProvider)
                                    .signOut();
                              },
                              prefix: const Icon(
                                FLucideIcons.logOut,
                                color: AppTheme.errorRed,
                                size: 17,
                              ),
                              child: Text(
                                'Sign Out / Go to Login',
                                style: AppTheme.inter(
                                  color: AppTheme.errorRed,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
