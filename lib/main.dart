import 'dart:async';
import 'dart:ui' show PlatformDispatcher, PointerDeviceKind;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:geolocator/geolocator.dart' show PermissionDeniedException;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/supabase_config.dart';
import 'core/services/location_service.dart';
import 'core/services/notification_service.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/input_sanitizer.dart';
import 'core/utils/web_url_strategy.dart';
import 'core/widgets/aroundu_ui.dart';
import 'core/widgets/friendly_error_view.dart';
import 'core/widgets/image_helper.dart';
import 'features/admin/presentation/controllers/admin_controller.dart';
import 'features/auth/data/repositories/auth_repository.dart';
import 'features/auth/presentation/screens/email_verification_screen.dart';
import 'features/auth/presentation/screens/login_screen.dart';
import 'features/auth/presentation/screens/reset_password_screen.dart';
import 'features/chat/presentation/controllers/proximity_rooms_controller.dart';
import 'features/connections/presentation/screens/main_layout.dart';
import 'features/discovery/data/repositories/user_repository.dart';
import 'features/discovery/presentation/controllers/discovery_providers.dart';
import 'features/discovery/presentation/controllers/user_providers.dart';
import 'features/onboarding/presentation/controllers/onboarding_providers.dart';
import 'features/onboarding/presentation/screens/location_permission_screen.dart';
import 'features/onboarding/presentation/screens/profile_setup_screen.dart';

void main() {
  // Location-denied errors are expected control flow, not crashes: the user
  // denying the browser/OS prompt (or an in-flight location future
  // completing after its provider was superseded). Without a zone guard
  // these surface in the Web console as "Uncaught (in promise)".
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      ErrorWidget.builder = (details) => FriendlyErrorView(details: details);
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
    },
    (error, stack) {
      if (error is LocationPermissionDeniedException ||
          error is LocationPermissionDeniedForeverException ||
          error is LocationServiceDisabledException ||
          error is PermissionDeniedException) {
        appLog('[AroundU] Location unavailable (handled): $error');
        return;
      }
      appLog('[AroundU] Unhandled zone error: $error');
    },
  );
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

  // Shows a slim scrollbar on every vertical scrollable, including phones
  // where Flutter's automatic scrollbar does not appear. Horizontal lists
  // keep their default behavior.
  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final bool isVertical =
        details.direction == AxisDirection.up ||
        details.direction == AxisDirection.down;
    if (!isVertical) return child;
    return Scrollbar(
      controller: details.controller,
      child: child,
    );
  }
}

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// Accessibility features for Forui with motion always enabled, so loading
/// indicators and other Forui animations keep running on every device.
FAccessibility foruiAccessibility() {
  final features = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
  return FAccessibility(
    accessibleNavigation: features.accessibleNavigation,
    motion: FAccessibilityMotion.all,
    focusHighlight: FocusManager.instance.highlightMode == FocusHighlightMode.traditional,
  );
}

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
      supportedLocales: FLocalizations.supportedLocales,
      localizationsDelegates: const [...FLocalizations.localizationsDelegates],
      themeMode: ThemeMode.dark,
      theme: AppTheme.darkTheme,
      darkTheme: AppTheme.darkTheme,
      scrollBehavior: const AppScrollBehavior(),
      builder: (context, child) {
        final foruiTheme = AppTheme.foruiThemeForContext(
          context,
          brightness: Brightness.dark,
        );
        final MediaQueryData mediaQueryData = MediaQuery.of(context);
        return MediaQuery(
          // Cap large system text sizes so rows, buttons, and cards do not
          // overflow; modest increases still apply.
          data: mediaQueryData.copyWith(
            textScaler: mediaQueryData.textScaler.clamp(maxScaleFactor: 1.1),
          ),
          child: _StartupPrecache(
            child: AnimatedTheme(
            data: AppTheme.darkTheme,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            child: FTheme(
              data: foruiTheme,
              // Keep Forui motion enabled even when the OS reports reduced
              // motion, otherwise FCircularProgress loading spinners freeze.
              accessibility: foruiAccessibility(),
              child: FToaster(
                child: FTooltipGroup(
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
          ),
        );
      },
      home: const OnboardingRouter(),
    );
  }
}

class _StartupPrecache extends StatefulWidget {
  const _StartupPrecache({required this.child});

  final Widget child;

  @override
  State<_StartupPrecache> createState() => _StartupPrecacheState();
}

class _StartupPrecacheState extends State<_StartupPrecache> {
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Start decoding the bundled logos before the first screen paints. The
    // screen renders immediately; the images are ready when they are asked for.
    preloadStartupAssets(context);
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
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
                    userModel.bio.trim().isNotEmpty);

            final hasMandatoryPhotos =
                userModel?.hasMandatoryPhotos ?? false;
            // Accounts that already finished registering (completed flag in
            // the DB or in auth metadata) enter the app directly. Legacy
            // rows created before the mandatory-photo rule may have only a
            // profile picture and no separate photo; requiring both here
            // forced those already-registered users back through Create
            // Profile on every login. The mandatory-photo rule still
            // applies to new profiles and to every profile save, and the
            // discovery RPCs still only surface profiles that satisfy it.
            final isRegisteredCompletedProfile =
                isProfileCompletedDb || isProfileCompletedMeta;
            final hasCompletedProfile = userModel != null &&
                (isRegisteredCompletedProfile ||
                    (hasMandatoryPhotos && isExistingCompletedProfile));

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
          // A signed-in user whose profile failed to load is not a new
          // user: never dump them into Create Profile because of a
          // transient network/fetch failure. Offer a retry instead.
          error: (error, stack) => const ProfileLoadErrorScreen(),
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
    return AppTheme.ensureForuiTheme(
      context,
      const FScaffold(
        childPad: false,
        child: AroundULoadingView(message: 'Loading AroundU...'),
      ),
    );
  }
}

/// Shown when a signed-in user's profile row cannot be loaded. The account
/// already exists, so this must not route into profile creation — retry the
/// fetch (or sign out) instead.
class ProfileLoadErrorScreen extends ConsumerWidget {
  const ProfileLoadErrorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        childPad: false,
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.errorRed.withValues(alpha: 0.12),
                          border: Border.all(
                            color: AppTheme.errorRed.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Icon(
                          FLucideIcons.cloudOff,
                          color: AppTheme.errorRed,
                          size: 36,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        "Couldn't load your profile",
                        style: AppTheme.sora(
                          color: AppTheme.textPrimary,
                          fontSize: 21,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.4,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'We could not load your profile. Please check your connection and try again.',
                        style: AppTheme.sora(
                          color: AppTheme.textSecondary,
                          fontSize: 13.5,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 26),
                      FButton(
                        onPress: () =>
                            ref.invalidate(currentUserModelProvider),
                        child: const Text('Try Again'),
                      ),
                      const SizedBox(height: 10),
                      FButton(
                        variant: .outline,
                        onPress: () async {
                          await SupabaseConfig.client.auth.signOut();
                        },
                        child: const Text('Sign Out'),
                      ),
                    ],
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

class AccountRestrictedScreen extends StatelessWidget {
  final bool isBanned;

  const AccountRestrictedScreen({super.key, required this.isBanned});

  @override
  Widget build(BuildContext context) {
    final title = isBanned ? 'Account Suspended' : 'Account Deleted';
    final description = isBanned
        ? 'Your account was suspended for breaking our rules.'
        : 'This account was deleted.';

    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        childPad: false,
        child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppTheme.errorRed.withValues(alpha: 0.12),
                        border: Border.all(
                          color: AppTheme.errorRed.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Icon(
                        isBanned
                            ? FLucideIcons.gavel
                            : FLucideIcons.userX,
                        color: AppTheme.errorRed,
                        size: 36,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      title,
                      style: AppTheme.sora(
                        color: AppTheme.textPrimary,
                        fontSize: 21,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.4,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      description,
                      style: AppTheme.sora(
                        color: AppTheme.textSecondary,
                        fontSize: 13.5,
                        height: 1.5,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 26),
                    FButton(
                      onPress: () async {
                        await SupabaseConfig.client.auth.signOut();
                      },
                      child: const Text('Sign Out'),
                    ),
                  ],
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


