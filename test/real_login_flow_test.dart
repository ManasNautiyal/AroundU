import 'dart:async';
import 'dart:convert';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/main.dart';
import 'package:aroundu/features/auth/presentation/screens/email_verification_screen.dart';
import 'package:aroundu/features/auth/presentation/screens/login_screen.dart';
import 'package:aroundu/features/connections/presentation/screens/main_layout.dart';
import 'package:aroundu/features/discovery/presentation/screens/radar_screen.dart';
import 'package:aroundu/features/onboarding/presentation/screens/location_permission_screen.dart';
import 'package:aroundu/features/onboarding/presentation/screens/profile_setup_screen.dart';

class _TestGeolocatorPlatform extends GeolocatorPlatform {
  LocationPermission permission = LocationPermission.whileInUse;
  bool serviceEnabled = true;
  bool throwOnPermissionCheck = false;
  bool hangLocationServiceCheck = false;
  Position position = Position(
    longitude: 77.5946,
    latitude: 12.9716,
    timestamp: DateTime(2026, 1, 1),
    accuracy: 5.0,
    altitude: 0.0,
    altitudeAccuracy: 1.0,
    heading: 0.0,
    headingAccuracy: 1.0,
    speed: 0.0,
    speedAccuracy: 1.0,
  );

  @override
  Future<LocationPermission> checkPermission() async {
    if (throwOnPermissionCheck) {
      throw MissingPluginException('No Geolocator implementation');
    }
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async => permission;

  @override
  Future<bool> isLocationServiceEnabled() async {
    if (hangLocationServiceCheck) {
      await Future<void>.delayed(const Duration(seconds: 30));
    }
    return serviceEnabled;
  }

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async {
    return position;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    return position;
  }

  @override
  Stream<ServiceStatus> getServiceStatusStream() =>
      Stream.value(serviceEnabled ? ServiceStatus.enabled : ServiceStatus.disabled);

  @override
  Stream<Position> getPositionStream({
    LocationSettings? locationSettings,
  }) =>
      Stream.value(position);
}

class _RoutingHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final resp = await _currentHttpHandler(request);
    return http.StreamedResponse(
      Stream.value(utf8.encode(resp.body)),
      resp.statusCode,
      contentLength: utf8.encode(resp.body).length,
      request: request,
      headers: resp.headers,
      reasonPhrase: resp.reasonPhrase ?? 'OK',
    );
  }
}

String _makeDummyJwt(String uid, String email) {
  String encode(Map<String, dynamic> map) =>
      base64Url.encode(utf8.encode(jsonEncode(map))).replaceAll('=', '');
  final header = encode({'alg': 'HS256', 'typ': 'JWT'});
  final exp = DateTime.now()
          .add(const Duration(hours: 2))
          .millisecondsSinceEpoch ~/
      1000;
  final payload = encode({
    'sub': uid,
    'email': email,
    'aud': 'authenticated',
    'role': 'authenticated',
    'exp': exp,
  });
  return '$header.$payload.sig';
}

Future<http.Response> Function(http.BaseRequest request) _currentHttpHandler =
    (req) async => http.Response('[]', 200);

Future<void> _cleanupWidgetTree(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  unawaited(Supabase.instance.client.realtime.disconnect());
  await tester.pump(const Duration(seconds: 8));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final testGeo = _TestGeolocatorPlatform();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    GeolocatorPlatform.instance = testGeo;

    await Supabase.initialize(
      url: 'https://lmbilqgougwqazkdsxaq.supabase.co',
      publishableKey: 'test-anon-key',
      httpClient: _RoutingHttpClient(),
      realtimeClientOptions: const RealtimeClientOptions(
        timeout: Duration(milliseconds: 200),
      ),
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
      ),
    );
  });

  setUp(() async {
    testGeo.permission = LocationPermission.whileInUse;
    testGeo.serviceEnabled = true;
    testGeo.throwOnPermissionCheck = false;
    testGeo.hangLocationServiceCheck = false;

    try {
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
  });

  Map<String, dynamic> makeSessionJson({
    required String uid,
    required String email,
    bool emailConfirmed = true,
    bool profileCompleted = true,
    String provider = 'email',
  }) {
    return {
      'access_token': _makeDummyJwt(uid, email),
      'token_type': 'bearer',
      'expires_in': 7200,
      'refresh_token': 'refresh-$uid',
      'user': {
        'id': uid,
        'aud': 'authenticated',
        'role': 'authenticated',
        'email': email,
        if (emailConfirmed) 'email_confirmed_at': '2026-01-01T00:00:00Z',
        'app_metadata': {'provider': provider},
        'user_metadata': {
          'name': 'Alice',
          'profile_completed': profileCompleted,
        },
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      },
    };
  }

  Map<String, dynamic> completeUserRow(String uid) => {
        'id': uid,
        'name': 'Alice',
        'bio': 'Hello world',
        // Mandatory pictures: profile picture + at least one photo.
        'profile_picture': 'https://cdn.example.com/pfp.jpg',
        'photos': [
          'https://cdn.example.com/pfp.jpg',
          'https://cdn.example.com/post1.jpg',
        ],
        'profile_pictures': <String>[],
        'posts': ['https://cdn.example.com/post1.jpg'],
        'interests': <String>['Coffee'],
        'age': 24,
        'gender': 'Female',
        'is_ghost_mode': false,
        'is_profile_completed': true,
        'is_banned': false,
        'is_deleted': false,
        'is_admin': false,
        'location': {
          'type': 'Point',
          'coordinates': [77.5946, 12.9716],
        },
        'last_active': DateTime.now().toIso8601String(),
      };

  testWidgets(
    'Real MyApp flow: email sign in reaches MainLayout without black screen or error (mobile)',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      _currentHttpHandler = (request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/v1/token')) {
          return http.Response(
            jsonEncode(makeSessionJson(uid: 'u-1', email: 'alice@gmail.com')),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/auth/v1/user')) {
          return http.Response(
            jsonEncode(
              makeSessionJson(uid: 'u-1', email: 'alice@gmail.com')['user'],
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/users')) {
          final accept = request.headers['Accept'] ?? '';
          if (request.method == 'GET' && accept.contains('vnd.pgrst.object')) {
            return http.Response(
              jsonEncode(completeUserRow('u-1')),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode([completeUserRow('u-1')]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
        );
      };

      await tester.pumpWidget(const ProviderScope(child: MyApp()));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(LoginScreen), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('signin_email')),
        'alice@gmail.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signin_password')),
        'Password123',
      );
      await tester.ensureVisible(find.widgetWithText(FButton, 'Sign In'));
      await tester.tap(find.widgetWithText(FButton, 'Sign In'));

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(tester.takeException(), isNull);
      expect(find.byType(MainLayout), findsOneWidget);
      expect(find.byType(RadarScreen), findsOneWidget);
      expect(find.byType(LoadingScreen), findsNothing);

      await _cleanupWidgetTree(tester);
    },
  );

  testWidgets(
    'Real MyApp flow: incomplete/missing DB profile reaches ProfileSetupScreen after sign in',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      _currentHttpHandler = (request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/v1/token')) {
          return http.Response(
            jsonEncode(
              makeSessionJson(
                uid: 'u-new',
                email: 'newuser@gmail.com',
                profileCompleted: false,
              ),
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/users')) {
          final accept = request.headers['Accept'] ?? '';
          if (accept.contains('vnd.pgrst.object')) {
            return http.Response(
              '{"code":"PGRST116","details":"Results contain 0 rows","message":"JSON object requested, multiple (or no) rows returned"}',
              406,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('[]', 200, headers: {'content-type': 'application/json'});
        }
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      };

      await tester.pumpWidget(const ProviderScope(child: MyApp()));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(
        find.byKey(const ValueKey('signin_email')),
        'newuser@gmail.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signin_password')),
        'Password123',
      );
      await tester.ensureVisible(find.widgetWithText(FButton, 'Sign In'));
      await tester.tap(find.widgetWithText(FButton, 'Sign In'));

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(tester.takeException(), isNull);
      expect(find.byType(ProfileSetupScreen), findsOneWidget);
      expect(find.byType(LoadingScreen), findsNothing);

      await _cleanupWidgetTree(tester);
    },
  );

  testWidgets(
    'Real MyApp flow: Geolocator MissingPluginException falls back to LocationPermissionScreen',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      testGeo.throwOnPermissionCheck = true;

      _currentHttpHandler = (request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/v1/token')) {
          return http.Response(
            jsonEncode(makeSessionJson(uid: 'u-geo', email: 'geo@gmail.com')),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/users')) {
          final accept = request.headers['Accept'] ?? '';
          if (request.method == 'GET' && accept.contains('vnd.pgrst.object')) {
            return http.Response(
              jsonEncode(completeUserRow('u-geo')),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode([completeUserRow('u-geo')]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      };

      await tester.pumpWidget(const ProviderScope(child: MyApp()));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(
        find.byKey(const ValueKey('signin_email')),
        'geo@gmail.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signin_password')),
        'Password123',
      );
      await tester.ensureVisible(find.widgetWithText(FButton, 'Sign In'));
      await tester.tap(find.widgetWithText(FButton, 'Sign In'));

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(tester.takeException(), isNull);
      expect(find.byType(LocationPermissionScreen), findsOneWidget);
      expect(find.byType(LoadingScreen), findsNothing);

      await _cleanupWidgetTree(tester);
    },
  );

  testWidgets(
    'Real MyApp flow: unverified user shows EmailVerificationScreen',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      _currentHttpHandler = (request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/v1/token')) {
          return http.Response(
            jsonEncode(
              makeSessionJson(
                uid: 'u-unv',
                email: 'unverified@gmail.com',
                emailConfirmed: false,
              ),
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      };

      await tester.pumpWidget(const ProviderScope(child: MyApp()));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(
        find.byKey(const ValueKey('signin_email')),
        'unverified@gmail.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signin_password')),
        'Password123',
      );
      await tester.ensureVisible(find.widgetWithText(FButton, 'Sign In'));
      await tester.tap(find.widgetWithText(FButton, 'Sign In'));

      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(tester.takeException(), isNull);
      expect(find.byType(EmailVerificationScreen), findsOneWidget);

      await _cleanupWidgetTree(tester);
    },
  );

  testWidgets(
    'Real MyApp flow: get_nearby_users RPC rows without is_profile_completed render in RadarScreen',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      _currentHttpHandler = (request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/v1/token')) {
          return http.Response(
            jsonEncode(makeSessionJson(uid: 'u-1', email: 'alice@gmail.com')),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/auth/v1/user')) {
          return http.Response(
            jsonEncode(
              makeSessionJson(uid: 'u-1', email: 'alice@gmail.com')['user'],
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/users')) {
          final accept = request.headers['Accept'] ?? '';
          if (request.method == 'GET' && accept.contains('vnd.pgrst.object')) {
            return http.Response(
              jsonEncode(completeUserRow('u-1')),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode([completeUserRow('u-1')]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/rpc/get_nearby_users')) {
          // Exact RETURNS TABLE columns from get_nearby_users SQL (no is_profile_completed)
          return http.Response(
            jsonEncode([
              {
                'id': 'u-nearby-1',
                'name': 'Maya',
                'age': 23,
                'bio': 'Coffee nearby',
                'gender': 'Female',
                'interests': ['Coffee', 'Music'],
                'photos': [
                  'https://cdn.example.com/pfp.jpg',
                  'https://cdn.example.com/post1.jpg',
                ],
                'profile_picture': 'https://cdn.example.com/pfp.jpg',
                'likes_count': 4,
                'lat_val': 12.9720,
                'lng_val': 77.5950,
                'distance_meters': 120.0,
                'last_active': DateTime.now().toIso8601String(),
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
        );
      };

      await tester.pumpWidget(const ProviderScope(child: MyApp()));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(
        find.byKey(const ValueKey('signin_email')),
        'alice@gmail.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signin_password')),
        'Password123',
      );
      await tester.ensureVisible(find.widgetWithText(FButton, 'Sign In'));
      await tester.tap(find.widgetWithText(FButton, 'Sign In'));

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(tester.takeException(), isNull);
      expect(find.byType(MainLayout), findsOneWidget);
      expect(find.byType(RadarScreen), findsOneWidget);
      expect(find.textContaining('Maya'), findsWidgets);
      expect(find.text('No one in range right now'), findsNothing);

      await _cleanupWidgetTree(tester);
    },
  );

  testWidgets(
    'Real MyApp flow (desktop): blocks table error does not stall nearby user discovery',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      _currentHttpHandler = (request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/v1/token')) {
          return http.Response(
            jsonEncode(makeSessionJson(uid: 'u-1', email: 'alice@gmail.com')),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/auth/v1/user')) {
          return http.Response(
            jsonEncode(
              makeSessionJson(uid: 'u-1', email: 'alice@gmail.com')['user'],
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/users')) {
          final accept = request.headers['Accept'] ?? '';
          if (request.method == 'GET' && accept.contains('vnd.pgrst.object')) {
            return http.Response(
              jsonEncode(completeUserRow('u-1')),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode([completeUserRow('u-1')]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/rest/v1/blocks')) {
          return http.Response('Internal Server Error', 500);
        }
        if (path.endsWith('/rest/v1/rpc/get_nearby_users')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'u-nearby-2',
                'name': 'Arjun',
                'age': 26,
                'bio': 'Exploring city',
                'gender': 'Male',
                'interests': ['Photography'],
                'photos': [
                  'https://cdn.example.com/pfp.jpg',
                  'https://cdn.example.com/post1.jpg',
                ],
                'profile_picture': 'https://cdn.example.com/pfp.jpg',
                'likes_count': 2,
                'lat_val': 12.9718,
                'lng_val': 77.5948,
                'distance_meters': 95.0,
                'last_active': DateTime.now().toIso8601String(),
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
        );
      };

      await tester.pumpWidget(const ProviderScope(child: MyApp()));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(
        find.byKey(const ValueKey('signin_email')),
        'alice@gmail.com',
      );
      await tester.enterText(
        find.byKey(const ValueKey('signin_password')),
        'Password123',
      );
      await tester.ensureVisible(find.widgetWithText(FButton, 'Sign In'));
      await tester.tap(find.widgetWithText(FButton, 'Sign In'));

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(tester.takeException(), isNull);
      expect(find.byType(MainLayout), findsOneWidget);
      expect(find.byType(RadarScreen), findsOneWidget);
      expect(find.textContaining('Arjun'), findsWidgets);
      expect(find.text('No one in range right now'), findsNothing);

      try {
        // Signing out must return cleanly to LoginScreen rather than stalling on LoadingScreen.
        await tester.runAsync(
          () => Supabase.instance.client.auth.signOut(scope: SignOutScope.local),
        );
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(tester.takeException(), isNull);
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byType(LoadingScreen), findsNothing);
      } finally {
        await _cleanupWidgetTree(tester);
      }
    },
  );

  testWidgets(
    'LoadingScreen displays visible spinner badge and label on dark canvas',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: LoadingScreen()),
      );
      expect(find.byType(FCircularProgress), findsOneWidget);
      expect(find.text('Loading AroundU...'), findsOneWidget);
    },
  );
}
