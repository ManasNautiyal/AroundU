import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/widgets/bottom_padding.dart';

import '../../../../core/services/app_observers.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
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
    with WidgetsBindingObserver {
  bool _isRequesting = false;
  bool _isAdvancing = false;
  Timer? _pollingTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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

    // Start location tracker after user grants permission (user gesture)
    ref.read(locationTrackerProvider).start();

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
          'Could not get location access. Please try again.',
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
          : 'Turn on Location to continue.',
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
          : 'Allow Location in Settings to continue.',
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
          'Allow Location to see people nearby.',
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
    return Title(title: 'Location · AroundU', color: AppTheme.black, child: AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        childPad: false,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: BottomPadding.of(context, minimum: 16),
              ),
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
                            // Proximity radar rings
                            Center(
                              child: SizedBox(
                                height: 184,
                                width: 184,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Container(
                                      width: 184,
                                      height: 184,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppTheme.textPrimaryColor(context)
                                              .withValues(alpha: 0.08),
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: 128,
                                      height: 128,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppTheme.textPrimaryColor(context)
                                              .withValues(alpha: 0.14),
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: 76,
                                      height: 76,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: AppTheme.borderColor(context),
                                          width: 1.0,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: AppTheme.textPrimaryColor(context),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            Text(
                              'Enable location',
                              style: AppTheme.sora(
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPrimary,
                                fontSize: 24,
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'We use your approximate location to show people nearby. Your exact spot is never shown.',
                              style: AppTheme.sora(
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
                                    ? 'Checking location'
                                    : 'Allow location',
                              ),
                            ),
                            const SizedBox(height: 8),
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
                                'Sign out',
                                style: AppTheme.sora(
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
    ));
  }
}


