import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:flutter_web_plugins/url_strategy.dart';

import 'features/auth/presentation/screens/login_screen.dart';
import 'features/auth/presentation/screens/email_verification_screen.dart';
import 'features/onboarding/presentation/screens/location_permission_screen.dart';
import 'features/onboarding/presentation/screens/profile_setup_screen.dart';
import 'features/connections/presentation/screens/main_layout.dart';
import 'features/onboarding/presentation/controllers/onboarding_providers.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'features/auth/data/repositories/auth_repository.dart';
import 'features/discovery/data/repositories/user_repository.dart';
import 'features/discovery/presentation/controllers/discovery_providers.dart';
import 'features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'features/admin/presentation/controllers/admin_controller.dart';
import 'core/services/notification_service.dart';
import 'core/services/app_observers.dart';
import 'core/services/location_service.dart';
import 'core/theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    usePathUrlStrategy();
  }
  await NotificationService.initialize();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // One-time cache purge: clear the local Firestore persistence cache
    // to remove oversized base64 documents that cause
    // SQLiteBlobTooBigException crashes. This runs once, then the flag
    // prevents it from running again on subsequent launches.
    if (!kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      final cacheCleared = prefs.getBool('firestore_cache_cleared_v1') ?? false;
      if (!cacheCleared) {
        try {
          await FirebaseFirestore.instance.clearPersistence();
          await prefs.setBool('firestore_cache_cleared_v1', true);
          debugPrint('Firestore local cache cleared successfully.');
        } catch (e) {
          debugPrint('Could not clear Firestore cache: $e');
        }
      }

      // Enable offline persistence with a bounded cache size.
      // A capped cache ensures that oversized documents are eventually evicted,
      // preventing SQLiteBlobTooBigException crashes on Android.
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: 50 * 1024 * 1024, // 50 MB
      );
    } else {
      // Enable multi-tab IndexedDB persistence for web
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: 30 * 1024 * 1024, // 30 MB for web
      );
    }
  } catch (e) {
    debugPrint(
      'Firebase initialization failed or unsupported on this platform: $e',
    );
  }
  runApp(const ProviderScope(child: MyApp()));
}

/// Enables mouse dragging, trackpad gestures, and touch on Flutter Web & Desktop.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
      };
}

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: 'AroundU',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: AppTheme.darkTheme,
      scrollBehavior: const AppScrollBehavior(),
      home: const OnboardingRouter(),
    );
  }
}

class OnboardingRouter extends ConsumerWidget {
  const OnboardingRouter({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AsyncValue<User?>>(authStateChangesProvider, (previous, next) {
      if (next is AsyncData<User?>) {
        final user = next.value;
        if (user == null) {
          final previousUid = previous?.value?.uid;
          if (previousUid != null && previousUid.isNotEmpty) {
            NotificationService.removeFcmToken(previousUid);
          }
          ref.invalidate(onboardingStepProvider);
          ref.invalidate(onboardingControllerProvider);
          ref.invalidate(currentUserModelProvider);
          ref.invalidate(ghostModeControllerProvider);
          ref.invalidate(proximityRoomsProvider);
          ref.invalidate(isAdminProvider);
        } else if (previous?.value?.uid != user.uid) {
          ref.invalidate(currentUserModelProvider);
          ref.invalidate(onboardingStepProvider);
          ref.invalidate(isAdminProvider);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            NotificationService.setupFCM(user.uid);
          });
        }
      }
    });

    final authState = ref.watch(authStateChangesProvider);

    return authState.when(
      data: (user) {
        if (user == null) {
          return const LoginScreen();
        }

        // Initialize and register FCM push notification token for the logged in user
        WidgetsBinding.instance.addPostFrameCallback((_) {
          NotificationService.setupFCM(user.uid);
        });

        // Skip email verification for Google (OAuth) users — their email
        // is inherently verified by Google. Firebase Auth may not always
        // mark emailVerified=true for Google accounts.
        final isGoogleUser = user.providerData
            .any((p) => p.providerId == 'google.com');
        if (!user.emailVerified && !isGoogleUser) {
          return EmailVerificationScreen(email: user.email ?? '');
        }

        // Start tracking and observing if logged in
        ref.watch(locationTrackerProvider);
        ref.watch(interactionObserverProvider(user.uid));
        ref.watch(lifecycleObserverProvider(user.uid));

        // 2. If authenticated, fetch and check their Firestore user profile status.
        final userModelAsync = ref.watch(currentUserModelProvider);
        final locationStatusAsync = ref.watch(
          locationPermissionAndServiceStatusProvider,
        );

        return userModelAsync.when(
          skipLoadingOnRefresh: true,
          data: (userModel) {
            // Check if this account was previously deleted/scrubbed.
            final isScrubbed = userModel != null && userModel.isDeleted;

            // Valid returning profile: exists and not scrubbed.
            // If userModel or userModel.name is temporarily empty, derive from auth user.
            final effectiveName = userModel?.name.trim().isNotEmpty == true
                ? userModel!.name.trim()
                : (user.displayName?.trim().isNotEmpty == true
                    ? user.displayName!.trim()
                    : (user.email != null && user.email!.contains('@')
                        ? user.email!.split('@').first
                        : 'AroundU User'));

            final hasValidProfile = !isScrubbed && effectiveName.isNotEmpty;

            if (hasValidProfile) {
              // SEC-02: Backfill email and provider in the private subcollection, and ensure root is purged
              if (user.email != null &&
                  user.email!.isNotEmpty &&
                  (userModel?.email == null || userModel!.email!.isEmpty)) {
                final isGoogle = user.providerData
                    .any((p) => p.providerId == 'google.com');
                FirebaseFirestore.instance
                    .collection('users')
                    .doc(user.uid)
                    .collection('private')
                    .doc('account')
                    .set({
                      'email': user.email!.trim().toLowerCase(),
                      'authProvider': isGoogle ? 'google.com' : 'password',
                      'updatedAt': FieldValue.serverTimestamp(),
                    }, SetOptions(merge: true))
                    .catchError((_) {});

                // Ensure legacy email is removed from public root document
                FirebaseFirestore.instance
                    .collection('users')
                    .doc(user.uid)
                    .update({
                      'email': FieldValue.delete(),
                      'authProvider': FieldValue.delete(),
                    })
                    .catchError((_) {});
              }
              // ── Returning user with a valid profile ──
              // Route directly to the main app; bypass onboarding step state
              // to avoid race conditions with stale step values.
              return locationStatusAsync.when(
                skipLoadingOnRefresh: true,
                data: (locationOk) {
                  if (locationOk) {
                    return const MainLayout();
                  } else {
                    return const LocationPermissionScreen();
                  }
                },
                loading: () => const LoadingScreen(),
                error: (error, stack) => const LocationPermissionScreen(),
              );
            }

            // ── New user or scrubbed account: run onboarding ──
            final step = ref.watch(onboardingStepProvider);

            if (step == 3) {
              // Profile was just created in this session; enter the main app.
              return locationStatusAsync.when(
                skipLoadingOnRefresh: true,
                data: (locationOk) {
                  if (locationOk) {
                    return const MainLayout();
                  } else {
                    return const LocationPermissionScreen();
                  }
                },
                loading: () => const LoadingScreen(),
                error: (error, stack) => const LocationPermissionScreen(),
              );
            }

            switch (step) {
              case 2:
                return const LocationPermissionScreen();
              case 1:
              case 0:
              default:
                return const ProfileSetupScreen();
            }
          },
          loading: () => const LoadingScreen(),
          error: (error, stack) => Scaffold(
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    'We couldn\'t load your profile right now.\nPlease check your connection and try again.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => ref.refresh(currentUserModelProvider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
      loading: () => const LoadingScreen(),
      error: (error, stack) =>
          Scaffold(
            backgroundColor: AppTheme.black,
            body: Center(
              child: Text(
                'Something went wrong while signing you in.\nPlease restart the app and try again.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  color: AppTheme.textSecondary,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
            ),
          ),
    );
  }
}

class LoadingScreen extends StatefulWidget {
  const LoadingScreen({super.key});

  @override
  State<LoadingScreen> createState() => _LoadingScreenState();
}

class _LoadingScreenState extends State<LoadingScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final iconSize = (screenWidth * 0.22).clamp(72.0, 110.0);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: AnimatedBuilder(
          animation: _pulseAnimation,
          builder: (context, child) {
            return Opacity(
              opacity: _pulseAnimation.value,
              child: Transform.scale(
                scale: _pulseAnimation.value,
                child: child,
              ),
            );
          },
          child: Image.asset(
            'assets/logo/app_icon.png',
            width: iconSize,
            height: iconSize,
            fit: BoxFit.contain,
          ),
        ),
      ),
    );
  }
}
