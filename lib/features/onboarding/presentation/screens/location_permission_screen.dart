import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/services/location_service.dart';
import '../controllers/onboarding_providers.dart';
import '../../../discovery/data/repositories/user_repository.dart';
import '../../../discovery/data/repositories/discovery_repository.dart';
import '../../../auth/data/repositories/auth_repository.dart';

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
    if (!mounted) return;
    _isRequesting = false;
    try {
      final locService = ref.read(locationServiceProvider);
      final serviceEnabled = await locService.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      final permission = await locService.checkPermission();
      if (permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse) {
        _onPermissionGranted();
      }
    } catch (_) {}
  }

  Future<void> _onPermissionGranted() async {
    _pollingTimer?.cancel();
    ref.invalidate(locationPermissionAndServiceStatusProvider);
    ref.invalidate(userPositionProvider);

    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid != null) {
      try {
        final pos = await ref
            .read(locationServiceProvider)
            .getCurrentPosition()
            .timeout(kIsWeb ? const Duration(seconds: 20) : const Duration(seconds: 4));
        await ref.read(discoveryRepositoryProvider).updateUserLocation(
          uid: uid,
          latitude: pos.latitude,
          longitude: pos.longitude,
        );
        ref.invalidate(currentUserModelProvider);
      } catch (_) {}
    }

    if (mounted) {
      ref.read(onboardingStepProvider.notifier).setStep(3);
    }
  }

  Future<void> _requestLocationPermission() async {
    setState(() => _isRequesting = true);

    try {
      final locService = ref.read(locationServiceProvider);

      final serviceEnabled = await locService.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          _showLocationServiceDisabledDialog();
        }
        return;
      }

      var permission = await locService.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await locService.requestPermission();
      }

      if (permission == LocationPermission.always ||
          (kIsWeb && permission == LocationPermission.whileInUse)) {
        _onPermissionGranted();
      } else if (permission == LocationPermission.whileInUse) {
        if (mounted) {
          _showAlwaysLocationDialog();
        }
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

  void _showLocationServiceDisabledDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.darkGray,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        title: Text(
          'Location Services Disabled',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            color: Colors.white,
            fontSize: 18,
          ),
        ),
        content: Text(
          kIsWeb
              ? 'Location services are disabled in your browser. Please allow location access for AroundU in your browser settings to continue.'
              : 'Your device GPS / Location Services are turned off. Please turn on Location in your device settings to continue.',
          style: GoogleFonts.inter(color: AppTheme.textSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          FilledButton(
            style: AppButtons.primary(borderRadius: 14),
            onPressed: () async {
              Navigator.pop(dialogContext);
              if (!kIsWeb) {
                await Geolocator.openLocationSettings();
              }
            },
            child: Text(kIsWeb ? 'Got It' : 'Turn On Location'),
          ),
        ],
      ),
    );
  }

  void _showPermissionDeniedForeverDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.darkGray,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        title: Text(
          'Permission Permanently Denied',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            color: Colors.white,
            fontSize: 18,
          ),
        ),
        content: Text(
          kIsWeb
              ? 'Location access was blocked in your browser. Click the lock/settings icon next to the URL in your browser address bar, set Location to "Allow", and reload the page.'
              : 'Location permission has been permanently denied for AroundU. Please enable Location in App Settings to proceed.',
          style: GoogleFonts.inter(color: AppTheme.textSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          FilledButton(
            style: AppButtons.primary(borderRadius: 14),
            onPressed: () async {
              Navigator.pop(dialogContext);
              if (!kIsWeb) {
                await Geolocator.openAppSettings();
              }
            },
            child: Text(kIsWeb ? 'Got It' : 'Open App Settings'),
          ),
        ],
      ),
    );
  }

  void _showAlwaysLocationDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.darkGray,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        title: Text(
          'Always-On Location Recommended',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            color: Colors.white,
            fontSize: 18,
          ),
        ),
        content: Text(
          'To ensure you never miss any nearby connections or local chat zones (even when the app runs in the background), please set location permission to "Always Allow" in your system settings.',
          style: GoogleFonts.inter(color: AppTheme.textSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _onPermissionGranted();
            },
            child: Text(
              'Keep "While Using"',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          FilledButton(
            style: AppButtons.primary(borderRadius: 14),
            onPressed: () async {
              Navigator.pop(dialogContext);
              await Geolocator.openAppSettings();
            },
            child: const Text('Change to "Always"'),
          ),
        ],
      ),
    );
  }

  void _showPermissionDeniedDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.darkGray,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        title: Text(
          'Location Access Required',
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            color: Colors.white,
            fontSize: 18,
          ),
        ),
        content: Text(
          'AroundU requires precise location permissions to calculate relative distances between you and other users. Please enable location services in your device settings.',
          style: GoogleFonts.inter(color: AppTheme.textSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              await Geolocator.openAppSettings();
            },
            child: Text(
              'Open Settings',
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          FilledButton(
            style: AppButtons.primary(borderRadius: 14),
            onPressed: () {
              Navigator.pop(dialogContext);
              _requestLocationPermission();
            },
            child: const Text('Try Again'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: IntrinsicHeight(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                      const Spacer(),

                      // Pulsing Radar Graphic
              Center(
                child: SizedBox(
                  height: 180,
                  width: 180,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Ring 1 (outer)
                      AnimatedBuilder(
                        animation: _pulseController,
                        builder: (context, child) {
                          return Container(
                            height: 180 * _pulseController.value,
                            width: 180 * _pulseController.value,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withAlpha(
                                (30 * (1 - _pulseController.value)).toInt(),
                              ),
                            ),
                          );
                        },
                      ),
                      // Ring 2 (inner)
                      AnimatedBuilder(
                        animation: _pulseController,
                        builder: (context, child) {
                          final val = (_pulseController.value + 0.5) % 1.0;
                          return Container(
                            height: 180 * val,
                            width: 180 * val,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withAlpha(
                                (50 * (1 - val)).toInt(),
                              ),
                            ),
                          );
                        },
                      ),
                      // Center Icon
                      Container(
                        height: 80,
                        width: 80,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.white.withAlpha(40),
                              blurRadius: 20,
                              spreadRadius: 4,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.location_on_rounded,
                          size: 40,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 48),

              // Headers
              Text(
                'Find Your Crowd',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  fontSize: 24,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'To discover nearby connections and matching vibes in the background, AroundU needs your location permission set to Always Allow.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  color: AppTheme.textSecondary,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),

              const Spacer(),

              // Primary Action Button
              FilledButton.icon(
                onPressed: _isRequesting ? null : _requestLocationPermission,
                icon: _isRequesting
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          valueColor: AlwaysStoppedAnimation(Colors.black),
                        ),
                      )
                    : const Icon(Icons.share_location_rounded, size: 20),
                label: Text(
                  'Enable Location',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (ref.watch(currentUserModelProvider).valueOrNull == null) ...[
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _onPermissionGranted,
                  child: Text(
                    'Maybe Later',
                    style: GoogleFonts.inter(
                      color: AppTheme.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () async {
                  await ref.read(authRepositoryProvider).signOut();
                },
                icon: const Icon(
                  Icons.logout_rounded,
                  color: Color(0xFFFF6B6B),
                  size: 18,
                ),
                label: Text(
                  'Sign Out / Go to Login',
                  style: GoogleFonts.inter(
                    color: const Color(0xFFFF6B6B),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
                      const SizedBox(height: 16),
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
);
  }
}
