import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'features/auth/presentation/screens/login_screen.dart';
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
import 'core/services/notification_service.dart';
import 'core/services/app_observers.dart';
import 'core/services/location_service.dart';
import 'core/theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.initialize();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // One-time cache purge: clear the local Firestore persistence cache
    // to remove oversized base64 documents that cause
    // SQLiteBlobTooBigException crashes. This runs once, then the flag
    // prevents it from running again on subsequent launches.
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
  } catch (e) {
    debugPrint(
      'Firebase initialization failed or unsupported on this platform: $e',
    );
  }
  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'AroundU',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: AppTheme.darkTheme,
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
          ref.invalidate(onboardingStepProvider);
          ref.invalidate(onboardingControllerProvider);
          ref.invalidate(currentUserModelProvider);
          ref.invalidate(ghostModeControllerProvider);
          ref.invalidate(proximityRoomsProvider);
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            NotificationService.requestPermissions();
          });
        }
      }
    });

    final authState = ref.watch(authStateChangesProvider);

    return authState.when(
      data: (user) {
        if (user == null || !user.emailVerified) {
          return const LoginScreen();
        }

        // Start tracking and observing if logged in
        ref.watch(locationTrackerProvider);
        ref.watch(interactionObserverProvider(user.uid));
        ref.watch(lifecycleObserverProvider(user.uid));

        // Backfill email and provider to Firestore for existing accounts
        if (user.email != null && user.email!.isNotEmpty) {
          final isGoogle = user.providerData
              .any((p) => p.providerId == 'google.com');
          FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .set({
                'email': user.email!.trim().toLowerCase(),
                'authProvider': isGoogle ? 'google.com' : 'password',
              }, SetOptions(merge: true))
              .catchError((_) {});
        }

        WidgetsBinding.instance.addPostFrameCallback((_) {
          NotificationService.requestPermissions();
        });

        // 2. If authenticated, fetch and check their Firestore user profile status.
        final userModelAsync = ref.watch(currentUserModelProvider);
        final locationStatusAsync = ref.watch(
          locationPermissionAndServiceStatusProvider,
        );

        return userModelAsync.when(
          data: (userModel) {
            // Check if this account was previously deleted/scrubbed.
            // Covers: isDeleted flag, name set to 'Deleted User' or '[Deleted Account]',
            // empty name, or ghost mode with deleted bio.
            final isScrubbed =
                userModel != null &&
                (userModel.isDeleted ||
                    userModel.name == 'Deleted User' ||
                    userModel.name.trim().isEmpty ||
                    userModel.name == '[Deleted Account]' ||
                    (userModel.isGhostMode &&
                        userModel.bio == 'This account has been deleted.'));

            // Treat scrubbed accounts as if they have no profile yet
            final hasValidProfile = userModel != null && !isScrubbed;

            if (hasValidProfile) {
              // ── Returning user with a valid profile ──
              // Route directly to the main app; bypass onboarding step state
              // to avoid race conditions with stale step values.
              return locationStatusAsync.when(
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
                return const ProfileSetupScreen();
              case 0:
              default:
                // For a logged-in user starting onboarding, route to profile setup (Step 1)
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (ref.read(onboardingStepProvider) == 0) {
                    ref.read(onboardingStepProvider.notifier).setStep(1);
                  }
                });
                return const ProfileSetupScreen();
            }
          },
          loading: () => const LoadingScreen(),
          error: (error, stack) => Scaffold(
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('Failed to load profile: $error'),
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
          Scaffold(body: Center(child: Text('Authentication error: $error'))),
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
    final iconSize = screenWidth * 0.22;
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
