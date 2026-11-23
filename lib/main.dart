import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'core/services/notification_service.dart';
import 'core/services/app_observers.dart';
import 'core/services/location_service.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/screens/login_screen.dart';
import 'features/auth/presentation/screens/email_verification_screen.dart';
import 'features/onboarding/presentation/screens/location_permission_screen.dart';
import 'features/onboarding/presentation/screens/profile_setup_screen.dart';
import 'features/connections/presentation/screens/main_layout.dart';
import 'features/onboarding/presentation/controllers/onboarding_providers.dart';
import 'features/auth/data/repositories/auth_repository.dart';
import 'features/discovery/data/repositories/user_repository.dart';
import 'features/discovery/presentation/controllers/discovery_providers.dart';
import 'features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'features/admin/presentation/controllers/admin_controller.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    usePathUrlStrategy();
  }

  // 1. Initialize local notifications
  await NotificationService.initialize();

  // 2. Initialize Supabase Backend (PostgreSQL, Auth, Realtime, Storage)
  await SupabaseConfig.initialize();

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
          final previousUid = previous?.value?.id;
          if (previousUid != null && previousUid.isNotEmpty) {
            NotificationService.removeFcmToken(previousUid);
          }
          ref.invalidate(onboardingStepProvider);
          ref.invalidate(onboardingControllerProvider);
          ref.invalidate(currentUserModelProvider);
          ref.invalidate(ghostModeControllerProvider);
          ref.invalidate(proximityRoomsProvider);
          ref.invalidate(isAdminProvider);
        } else if (previous?.value?.id != user.id) {
          ref.invalidate(currentUserModelProvider);
          ref.invalidate(onboardingStepProvider);
          ref.invalidate(isAdminProvider);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            NotificationService.setupFCM(user.id);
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

        WidgetsBinding.instance.addPostFrameCallback((_) {
          NotificationService.setupFCM(user.id);
        });

        final isGoogleUser = user.appMetadata['provider'] == 'google';
        if (!user.emailVerified && !isGoogleUser) {
          return EmailVerificationScreen(email: user.email ?? '');
        }

        // Start tracking and observing if logged in
        ref.watch(locationTrackerProvider);
        ref.watch(interactionObserverProvider(user.id));
        ref.watch(lifecycleObserverProvider(user.id));

        // Fetch user profile
        final userModelAsync = ref.watch(currentUserModelProvider);
        final locationStatusAsync = ref.watch(
          locationPermissionAndServiceStatusProvider,
        );

        return userModelAsync.when(
          skipLoadingOnRefresh: true,
          data: (userModel) {
            final isScrubbed = userModel != null && userModel.isDeleted;
            final effectiveName = userModel?.name.trim().isNotEmpty == true
                ? userModel!.name.trim()
                : (user.displayName?.trim().isNotEmpty == true
                    ? user.displayName!.trim()
                    : (user.email != null && user.email!.contains('@')
                        ? user.email!.split('@').first
                        : 'AroundU User'));

            final hasValidProfile = !isScrubbed && effectiveName.isNotEmpty;

            if (hasValidProfile) {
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

            final step = ref.watch(onboardingStepProvider);
            if (step == 3) {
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

            return const ProfileSetupScreen();
          },
          loading: () => const LoadingScreen(),
          error: (error, stack) => const ProfileSetupScreen(),
        );
      },
      loading: () => const LoadingScreen(),
      error: (error, stack) => const LoginScreen(),
    );
  }
}

class LoadingScreen extends StatelessWidget {
  const LoadingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation(Colors.white),
        ),
      ),
    );
  }
}
