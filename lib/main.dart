import 'dart:async';
import 'dart:ui' show PlatformDispatcher, PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'core/utils/input_sanitizer.dart';
import 'core/utils/web_url_strategy.dart';
import 'core/services/notification_service.dart';
import 'core/services/app_observers.dart';
import 'core/services/location_service.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/screens/login_screen.dart';
import 'features/auth/presentation/screens/email_verification_screen.dart';
import 'features/auth/presentation/screens/reset_password_screen.dart';
import 'features/onboarding/presentation/screens/location_permission_screen.dart';
import 'features/onboarding/presentation/screens/profile_setup_screen.dart';
import 'features/connections/presentation/screens/main_layout.dart';
import 'features/onboarding/presentation/controllers/onboarding_providers.dart';
import 'features/auth/data/repositories/auth_repository.dart';
import 'features/discovery/data/repositories/user_repository.dart';
import 'features/discovery/presentation/controllers/discovery_providers.dart';
import 'features/discovery/presentation/controllers/user_providers.dart';
import 'features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'features/admin/presentation/controllers/admin_controller.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PlatformDispatcher.instance.onError = (error, stack) {
    appLog('[AroundU] Unhandled async error: $error');
    return true;
  };
  if (kIsWeb) {
    useSafePathUrlStrategy();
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

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  StreamSubscription<AuthState>? _authSubscription;
  bool _pendingPasswordRecovery = false;
  bool _isShowingPasswordRecovery = false;

  void _openResetPasswordScreen() {
    if (_isShowingPasswordRecovery) return;
    final nav = rootNavigatorKey.currentState;
    if (nav == null) {
      _pendingPasswordRecovery = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pendingPasswordRecovery) {
          _pendingPasswordRecovery = false;
          _openResetPasswordScreen();
        }
      });
      return;
    }
    _pendingPasswordRecovery = false;
    _isShowingPasswordRecovery = true;
    nav
        .push(
          MaterialPageRoute(
            builder: (_) => const ResetPasswordScreen(isFromRecovery: true),
          ),
        )
        .whenComplete(() {
      if (mounted) {
        _isShowingPasswordRecovery = false;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    try {
      _authSubscription =
          SupabaseConfig.client.auth.onAuthStateChange.listen((data) {
        if (data.event == AuthChangeEvent.passwordRecovery) {
          _openResetPasswordScreen();
        }
      });
    } catch (_) {
      // Ignored if Supabase client is not yet initialized (e.g. in unit/widget tests)
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_pendingPasswordRecovery) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pendingPasswordRecovery) {
          _openResetPasswordScreen();
        }
      });
    }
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

class OnboardingRouter extends ConsumerStatefulWidget {
  const OnboardingRouter({super.key});

  @override
  ConsumerState<OnboardingRouter> createState() => _OnboardingRouterState();
}

class _OnboardingRouterState extends ConsumerState<OnboardingRouter> {
  String? _lastSetupFcmUid;

  void _invalidateUserScopedProviders() {
    ref.invalidate(onboardingStepProvider);
    ref.invalidate(onboardingControllerProvider);
    ref.invalidate(currentUserModelProvider);
    ref.invalidate(userProfileProvider);
    ref.invalidate(ghostModeControllerProvider);
    ref.invalidate(proximityRoomsProvider);
    ref.invalidate(isAdminProvider);
    ref.invalidate(geoQueryCenterProvider);
    ref.invalidate(userPositionProvider);
    ref.invalidate(locationPermissionAndServiceStatusProvider);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<User?>>(authStateChangesProvider, (previous, next) {
      if (next is AsyncData<User?>) {
        final user = next.valueOrNull;
        if (user == null) {
          _lastSetupFcmUid = null;
          final previousUid = previous?.valueOrNull?.id;
          if (previousUid != null && previousUid.isNotEmpty) {
            NotificationService.removeFcmToken(previousUid);
          }
          _invalidateUserScopedProviders();
        } else if (previous?.valueOrNull?.id != user.id) {
          _invalidateUserScopedProviders();
        }
      }
    });

    final authState = ref.watch(authStateChangesProvider);

    return authState.when(
      data: (user) {
        if (user == null) {
          return const LoginScreen();
        }

        if (_lastSetupFcmUid != user.id) {
          _lastSetupFcmUid = user.id;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            NotificationService.setupFCM(user.id);
          });
        }

        if (!user.emailVerified && !user.isOAuthUser) {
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
            if (userModel != null && userModel.isAccountRestricted) {
              return AccountRestrictedScreen(isBanned: userModel.isBanned);
            }
            final isProfileCompletedMeta =
                user.userMetadata?['profile_completed'] == true;
            final isProfileCompletedDb =
                userModel?.isProfileCompleted == true;
            final isExistingCompletedProfile = userModel != null &&
                userModel.name.trim().isNotEmpty &&
                (userModel.age != null ||
                    userModel.bio.trim().isNotEmpty ||
                    userModel.interests.isNotEmpty);

            final hasCompletedProfile = userModel != null &&
                (isProfileCompletedMeta ||
                    isProfileCompletedDb ||
                    isExistingCompletedProfile);

            if (hasCompletedProfile) {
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
            if (step >= 2) {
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
      loading: () {
        try {
          final current = SupabaseConfig.client.auth.currentUser;
          if (current == null) {
            return const LoginScreen();
          }
        } catch (_) {
          return const LoginScreen();
        }
        return const LoadingScreen();
      },
      error: (error, stack) => const LoginScreen(),
    );
  }
}

class LoadingScreen extends StatelessWidget {
  const LoadingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.darkGray,
                border: Border.all(color: AppTheme.borderGray, width: 0.8),
              ),
              child: const CircularProgressIndicator(
                strokeWidth: 2.2,
                valueColor: AlwaysStoppedAnimation(Colors.white),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Loading AroundU...',
              style: TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AccountRestrictedScreen extends StatelessWidget {
  final bool isBanned;

  const AccountRestrictedScreen({super.key, required this.isBanned});

  @override
  Widget build(BuildContext context) {
    final title = isBanned ? 'Account Suspended' : 'Account Deleted';
    final description = isBanned
        ? 'Your account has been suspended for violating community guidelines.'
        : 'This account has been deleted or deactivated.';

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32.0),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.darkGray,
                      border: Border.all(color: AppTheme.borderGray),
                    ),
                    child: Icon(
                      isBanned
                          ? Icons.gavel_rounded
                          : Icons.person_off_outlined,
                      color: AppTheme.errorRed,
                      size: 40,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    description,
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 14,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: AppButtons.primary(borderRadius: 14),
                      onPressed: () async {
                        await SupabaseConfig.client.auth.signOut();
                      },
                      child: const Text('Sign Out'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
