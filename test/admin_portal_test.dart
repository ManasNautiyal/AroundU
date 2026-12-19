import 'dart:async';
import 'dart:convert';

import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:aroundu/core/theme/app_theme.dart';
import 'package:aroundu/features/admin/data/repositories/admin_repository.dart';
import 'package:aroundu/features/admin/presentation/controllers/admin_controller.dart';
import 'package:aroundu/features/admin/presentation/screens/admin_portal_screen.dart';
import 'package:aroundu/features/admin/presentation/widgets/admin_user_profile_sheet.dart';

class _MockHttpClient extends http.BaseClient {
  final Future<http.Response> Function(http.BaseRequest request, String body)
      _handler;

  _MockHttpClient(this._handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bodyBytes = await request.finalize().toBytes();
    final resp = await _handler(request, utf8.decode(bodyBytes));
    return http.StreamedResponse(
      Stream.value(resp.bodyBytes),
      resp.statusCode,
      headers: resp.headers,
      request: request,
    );
  }
}

SupabaseClient _createClient(_MockHttpClient httpClient) => SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: httpClient,
    );

http.Response _jsonResponse(Object? body, {int statusCode = 200}) =>
    http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json'},
    );

class _FakeAdminRepository extends AdminRepository {
  _FakeAdminRepository({required super.client});

  final List<({String uid, bool isBanned})> banCalls = [];
  final List<({String reportId, String status})> reportStatusCalls = [];
  final List<String> fetchedProfileIds = [];
  Map<String, AdminUserProfile> profilesById = {};

  @override
  Future<AdminUserProfile?> fetchUserProfile(String uid) async {
    fetchedProfileIds.add(uid);
    return profilesById[uid];
  }

  @override
  Future<void> setBanStatus(String uid, bool isBanned) async {
    banCalls.add((uid: uid, isBanned: isBanned));
  }

  @override
  Future<void> updateReportStatus(String reportId, String status) async {
    reportStatusCalls.add((reportId: reportId, status: status));
  }
}

void main() {
  group('ParsedReportDetails', () {
    test('parses chat report source, matchId, and explanation with pipes intact',
        () {
      final parsed = ParsedReportDetails.fromMap({
        'reason': 'Harassment or bullying',
        'details':
            'chat report: match-42 | Sent threats | repeated messages after warning',
      });

      expect(parsed.reason, 'Harassment or bullying');
      expect(parsed.sourceLabel, 'Chat');
      expect(parsed.matchId, 'match-42');
      expect(
        parsed.explanation,
        'Sent threats | repeated messages after warning',
      );
      expect(parsed.hasExplanation, isTrue);
    });

    test('parses profile and reel reports with and without extra explanation',
        () {
      final reelOnly = ParsedReportDetails.fromMap({
        'reason': 'Spam or scam',
        'details': 'reel report',
      });
      expect(reelOnly.sourceLabel, 'Discovery Reel');
      expect(reelOnly.matchId, isNull);
      expect(reelOnly.hasExplanation, isFalse);

      final profileWithText = ParsedReportDetails.fromMap({
        'reason': 'Fake profile or impersonation',
        'details': 'profile report | Using celebrity photos to scam users',
      });
      expect(profileWithText.sourceLabel, 'Profile');
      expect(
        profileWithText.explanation,
        'Using celebrity photos to scam users',
      );
      expect(profileWithText.hasExplanation, isTrue);
    });

    test('preserves raw unprefixed details as explanation', () {
      final legacy = ParsedReportDetails.fromMap({
        'reason': 'Other',
        'details': 'User posted harmful external links | suspicious behavior',
      });

      expect(legacy.sourceLabel, isNull);
      expect(
        legacy.explanation,
        'User posted harmful external links | suspicious behavior',
      );
      expect(legacy.hasExplanation, isTrue);
    });
  });

  group('AdminRepository hydration', () {
    test(
        'streamReports hydrates reported_user and reporter_user profiles cleanly',
        () async {
      const reportedUuid = '11111111-1111-4111-8111-111111111111';
      const reporterUuid = '22222222-2222-4222-8222-222222222222';

      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.url.path.endsWith('/rest/v1/reports')) {
          return _jsonResponse([
            {
              'id': 'rep-1',
              'reporter_id': reporterUuid,
              'reported_user_id': reportedUuid,
              'reason': 'Harassment or bullying',
              'details': 'profile report | Repeatedly harassed me',
              'status': 'pending',
              'created_at': '2026-12-10T10:00:00Z',
            },
          ]);
        }
        if (req.url.path.endsWith('/rest/v1/users')) {
          return _jsonResponse([
             {
               'id': reportedUuid,
               'name': 'Alex Trouble',
               'email': 'alex@example.com',
               'bio': 'Troublesome bio',
               'age': 27,
               'gender': 'male',
               'photos': <String>[],
               'profile_picture': '',
              'likes_count': 4,
              'is_profile_completed': true,
              'is_ghost_mode': false,
              'is_banned': false,
              'is_deleted': false,
              'is_admin': false,
              'is_email_verified': true,
              'last_active': '2026-12-10T09:00:00Z',
              'created_at': '2026-12-01T09:00:00Z',
            },
             {
               'id': reporterUuid,
               'name': 'Sam Reporter',
               'email': 'sam@example.com',
               'bio': 'Friendly user',
               'age': 24,
               'gender': 'female',
               'photos': <String>[],
               'profile_picture': '',
              'likes_count': 12,
              'is_profile_completed': true,
              'is_ghost_mode': false,
              'is_banned': false,
              'is_deleted': false,
              'is_admin': false,
              'is_email_verified': true,
              'last_active': '2026-12-10T09:30:00Z',
              'created_at': '2026-12-01T09:00:00Z',
            },
          ]);
        }
        return _jsonResponse([]);
      }));

      final repo = AdminRepository(client: client);
      final snapshot = await repo.streamReports().first;

      expect(snapshot.docs, hasLength(1));
      final data = snapshot.docs.first.data();
      expect((data['reported_user'] as Map)['name'], 'Alex Trouble');
      expect((data['reporter_user'] as Map)['name'], 'Sam Reporter');
    });

    test(
        'fetchUsersByIds falls back to get_profiles_summary RPC when direct select fails',
        () async {
      const targetUuid = '33333333-3333-4333-8333-333333333333';
      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.url.path.endsWith('/rest/v1/users')) {
          return _jsonResponse({'message': 'RLS error'}, statusCode: 403);
        }
        if (req.url.path.endsWith('/rest/v1/rpc/get_profiles_summary')) {
          return _jsonResponse([
             {
               'id': targetUuid,
               'name': 'Fallback User',
               'age': 22,
               'bio': 'Loaded via RPC',
               'gender': 'other',
               'photos': <String>[],
               'profile_picture': '',
              'likes_count': 3,
              'is_ghost_mode': false,
              'is_deleted': false,
              'is_banned': false,
              'is_profile_completed': true,
              'last_active': '2026-12-10T08:00:00Z',
            },
          ]);
        }
        return _jsonResponse([]);
      }));

      final repo = AdminRepository(client: client);
      final profile = await repo.fetchUserProfile(targetUuid);

      expect(profile, isNotNull);
      expect(profile!.name, 'Fallback User');
      expect(profile.bio, 'Loaded via RPC');
    });

    test('streamReports still emits reports if user hydration fails', () async {
      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.url.path.endsWith('/rest/v1/reports')) {
          return _jsonResponse([
            {
              'id': 'rep-2',
              'reporter_id': 'u-r1',
              'reported_user_id': 'u-t1',
              'reason': 'Spam or scam',
              'details': 'reel report | Promotional spam links',
              'status': 'pending',
              'created_at': '2026-12-10T10:00:00Z',
            },
          ]);
        }
        if (req.url.path.endsWith('/rest/v1/users')) {
          return _jsonResponse({'message': 'Timeout'}, statusCode: 500);
        }
        return _jsonResponse([]);
      }));

      final repo = AdminRepository(client: client);
      final snapshot = await repo.streamReports().first;

      expect(snapshot.docs, hasLength(1));
      expect(
        snapshot.docs.first.data()['details'],
        'reel report | Promotional spam links',
      );
    });

    test(
        'streamReports excludes dismissed reports in query and fallback filter',
        () async {
      String? requestedStatusFilter;
      final client = _createClient(_MockHttpClient((req, _) async {
        if (req.url.path.endsWith('/rest/v1/reports')) {
          requestedStatusFilter = req.url.queryParameters['status'];
          return _jsonResponse([
            {
              'id': 'rep-keep',
              'reporter_id': 'u-r1',
              'reported_user_id': 'u-t1',
              'reason': 'Harassment or bullying',
              'details': 'profile report | Repeated harassment',
              'status': 'pending',
              'created_at': '2026-12-10T10:00:00Z',
            },
            {
              'id': 'rep-dismissed',
              'reporter_id': 'u-r2',
              'reported_user_id': 'u-t2',
              'reason': 'Other',
              'details': 'reel report | Already dismissed',
              'status': 'dismissed',
              'created_at': '2026-12-09T10:00:00Z',
            },
          ]);
        }
        if (req.url.path.endsWith('/rest/v1/users')) {
          return _jsonResponse([]);
        }
        return _jsonResponse([]);
      }));

      final repo = AdminRepository(client: client);
      final snapshot = await repo.streamReports().first;

      expect(requestedStatusFilter, 'neq.dismissed');
      expect(snapshot.docs, hasLength(1));
      expect(snapshot.docs.first.id, 'rep-keep');
    });
  });

  group('AdminPortalScreen UI', () {
    Widget buildTestPortal({
      required _FakeAdminRepository repo,
      required List<AdminDocSnapshot> reports,
      List<AdminDocSnapshot> users = const [],
    }) {
      return ProviderScope(
        overrides: [
          adminRepositoryProvider.overrideWithValue(repo),
          isAdminProvider.overrideWith((ref) async => true),
          adminStatsProvider.overrideWith(
            (ref) async => AdminStats(
              totalUsers: users.length,
              totalReports: reports
                  .where((r) => (r.data()['status'] ?? 'pending') == 'pending')
                  .length,
              activeProximityRooms: 0,
              totalMatches: 0,
            ),
          ),
          adminUsersStreamProvider
              .overrideWith((ref) => Stream.value(AdminQuerySnapshot(users))),
          adminReportsStreamProvider
              .overrideWith((ref) => Stream.value(AdminQuerySnapshot(reports))),
          adminProximityRoomsStreamProvider.overrideWith(
            (ref) => Stream.value(const AdminQuerySnapshot([])),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const AdminPortalScreen(),
        ),
      );
    }

    testWidgets(
      'Reports tab shows explanation details and opens Reported User and Reporter profiles',
      (tester) async {
        tester.view.physicalSize = const Size(900, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final client = _createClient(
          _MockHttpClient((_, _) async => _jsonResponse([])),
        );
        final repo = _FakeAdminRepository(client: client);

        final reports = [
          const AdminDocSnapshot('rep-100', {
            'id': 'rep-100',
            'reporter_id': 'u-reporter',
            'reported_user_id': 'u-reported',
            'reason': 'Harassment or bullying',
            'details':
                'chat report: match-999 | Sent unsolicited threatening messages',
            'status': 'pending',
            'created_at': '2026-12-10T10:30:00Z',
            'reported_user': {
              'id': 'u-reported',
              'name': 'Jordan Violator',
              'email': 'jordan@example.com',
              'bio': 'Jordan profile bio for admin inspection',
              'age': 28,
              'gender': 'male',
              'photos': <String>[],
              'profile_picture': '',
              'likes_count': 7,
              'is_profile_completed': true,
              'is_ghost_mode': false,
              'is_banned': false,
              'is_deleted': false,
              'is_admin': false,
              'is_email_verified': false,
            },
            'reporter_user': {
              'id': 'u-reporter',
              'name': 'Casey Reporter',
              'email': 'casey@example.com',
              'bio': 'Casey profile bio',
              'age': 25,
              'gender': 'female',
              'photos': <String>[],
              'profile_picture': '',
              'likes_count': 15,
              'is_profile_completed': true,
              'is_ghost_mode': false,
              'is_banned': false,
              'is_deleted': false,
              'is_admin': false,
              'is_email_verified': true,
            },
          }),
          const AdminDocSnapshot('rep-101', {
            'id': 'rep-101',
            'reporter_id': 'u-reporter',
            'reported_user_id': 'u-resolved',
            'reason': 'Other',
            'details': 'reel report',
            'status': 'resolved',
            'created_at': '2026-12-09T10:30:00Z',
          }),
          const AdminDocSnapshot('rep-102', {
            'id': 'rep-102',
            'reporter_id': 'u-reporter',
            'reported_user_id': 'u-dismissed',
            'reason': 'Inappropriate behavior',
            'details': 'profile report | Hidden dismissed report',
            'status': 'dismissed',
            'created_at': '2026-12-08T10:30:00Z',
          }),
        ];

        await tester.pumpWidget(buildTestPortal(repo: repo, reports: reports));
        await tester.pumpAndSettle();

        // Switch to Reports tab
        await tester.tap(find.text('Reports'));
        await tester.pumpAndSettle();

        // Verify reason, source, matchId, and full explanation are visible
        expect(find.text('Harassment or bullying'), findsOneWidget);
        expect(find.text('Via Chat'), findsOneWidget);
        expect(
          find.text('Sent unsolicited threatening messages'),
          findsOneWidget,
        );
        expect(find.text('Chat Match ID: match-999'), findsOneWidget);
        expect(
          find.text('No additional explanation provided by the reporter.'),
          findsOneWidget,
        );
        expect(find.text('Hidden dismissed report'), findsNothing);
        expect(find.textContaining('Dismissed ('), findsNothing);

        // Verify user names & emails are displayed on report cards
        expect(find.text('Jordan Violator'), findsOneWidget);
        expect(find.text('Casey Reporter'), findsOneWidget);

        // Filter to Pending hides resolved report
        await tester.tap(find.text('Pending (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Harassment or bullying'), findsOneWidget);
        expect(find.text('Other'), findsNothing);

        // Tap Reported User card -> opens AdminUserProfileSheet
        await tester.tap(find.text('Jordan Violator'));
        await tester.pumpAndSettle();

        expect(find.byType(AdminUserProfileSheet), findsOneWidget);
        expect(find.textContaining('Jordan profile bio for admin inspection'), findsOneWidget);
        expect(find.text('jordan@example.com'), findsOneWidget);
        expect(find.text('u-reported'), findsOneWidget);
        expect(find.text('ACTIVE'), findsNothing);
        expect(find.text('Last Active'), findsNothing);

        // Close sheet and tap Reporter card -> opens Reporter's profile
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(AdminUserProfileSheet), findsNothing);

        await tester.tap(find.text('Casey Reporter'));
        await tester.pumpAndSettle();
        expect(find.byType(AdminUserProfileSheet), findsOneWidget);
        expect(find.textContaining('Casey profile bio'), findsOneWidget);
        expect(find.text('casey@example.com'), findsOneWidget);
      },
    );

    testWidgets(
      'Reports tab loads missing profile on demand and confirms Ban User action',
      (tester) async {
        tester.view.physicalSize = const Size(800, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final client = _createClient(
          _MockHttpClient((_, _) async => _jsonResponse([])),
        );
        final repo = _FakeAdminRepository(client: client)
          ..profilesById = {
            'u-missing': const AdminUserProfile(
              uid: 'u-missing',
              name: 'Fetched On Demand',
              email: 'ondemand@example.com',
              bio: 'Fetched live by ID\nTravel',
              age: 30,
            ),
          };

        const reports = [
          AdminDocSnapshot('rep-200', {
            'id': 'rep-200',
            'reporter_id': 'u-r2',
            'reported_user_id': 'u-missing',
            'reason': 'Spam or scam',
            'details': 'profile report | Scam crypto links in bio',
            'status': 'pending',
            'created_at': '2026-12-10T10:30:00Z',
          }),
        ];

        await tester.pumpWidget(buildTestPortal(repo: repo, reports: reports));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('admin_portal_header')),
            matching: find.text('Admin'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('admin_portal_header')),
            matching: find.text('ADMIN'),
          ),
          findsNothing,
        );

        await tester.tap(find.text('Reports'));
        await tester.pumpAndSettle();

        // Tap unhydrated reported user -> triggers fetchUserProfile('u-missing')
        await tester.tap(find.text('User u-missin...'));
        await tester.pumpAndSettle();

        expect(repo.fetchedProfileIds, contains('u-missing'));
        expect(find.textContaining('Fetched On Demand'), findsOneWidget);
        expect(find.textContaining('Fetched live by ID'), findsOneWidget);
        expect(find.textContaining('Travel'), findsOneWidget);
        expect(find.text('ondemand@example.com'), findsOneWidget);

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        // Tap Ban User on report card -> confirm dialog -> calls setBanStatus + updateReportStatus
        await tester.tap(find.widgetWithText(FButton, 'Ban User'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Ban '), findsWidgets);
        // Confirm button in dialog
        final dialogConfirm = find.descendant(
          of: find.byType(FDialog),
          matching: find.widgetWithText(FButton, 'Ban User'),
        );
        await tester.tap(dialogConfirm);
        await tester.pumpAndSettle();

        expect(repo.banCalls, [(uid: 'u-missing', isBanned: true)]);
        expect(
          repo.reportStatusCalls,
          [(reportId: 'rep-200', status: 'resolved_banned')],
        );
      },
    );

    testWidgets(
      'Users tab opens AdminUserProfileSheet when tapping a user row',
      (tester) async {
        tester.view.physicalSize = const Size(900, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final client = _createClient(
          _MockHttpClient((_, _) async => _jsonResponse([])),
        );
        final repo = _FakeAdminRepository(client: client)
          ..profilesById = {
            'u-reported': const AdminUserProfile(
              uid: 'u-reported',
              name: 'Jordan Violator',
              email: 'jordan@example.com',
              bio: 'Jordan profile bio for admin inspection Gaming',
              age: 28,
              gender: 'male',
              isProfileCompleted: true,
              isGhostMode: false,
              isBanned: false,
              isDeleted: false,
              isAdmin: false,
              isEmailVerified: false,
              likesCount: 7,
            ),
            'u-reporter': const AdminUserProfile(
              uid: 'u-reporter',
              name: 'Casey Reporter',
              email: 'casey@example.com',
              bio: 'Casey profile bio',
              age: 25,
              gender: 'female',
              isProfileCompleted: true,
              isGhostMode: false,
              isBanned: false,
              isDeleted: false,
              isAdmin: false,
              isEmailVerified: true,
              likesCount: 15,
            ),
            'u-1': const AdminUserProfile(
              uid: 'u-1',
              name: 'Maya Lin',
              email: 'maya@example.com',
              bio: 'Coffee & Design enthusiast',
              age: 26,
              gender: 'female',
              isProfileCompleted: true,
              isGhostMode: false,
              isBanned: false,
              isDeleted: false,
              isAdmin: false,
              isEmailVerified: true,
              likesCount: 21,
            ),
          };

        const users = [
          AdminDocSnapshot('u-1', {
            'id': 'u-1',
            'name': 'Maya Lin',
             'email': 'maya@example.com',
             'bio': 'Coffee & Design enthusiast',
             'age': 26,
             'gender': 'female',
             'photos': <String>[],
             'profile_picture': '',
            'likes_count': 21,
            'is_profile_completed': true,
            'is_ghost_mode': false,
            'is_banned': false,
            'is_deleted': false,
            'is_admin': false,
            'is_email_verified': true,
          }),
        ];

        await tester.pumpWidget(
          buildTestPortal(repo: repo, reports: const [], users: users),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Users'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Maya Lin'));
        await tester.pumpAndSettle();

        expect(find.byType(AdminUserProfileSheet), findsOneWidget);
        expect(find.text('Coffee & Design enthusiast'), findsOneWidget);
        expect(find.textContaining('Design'), findsOneWidget);
        expect(find.text('maya@example.com'), findsOneWidget);
      },
    );

    testWidgets(
      'AdminPortalScreen and AdminUserProfileSheet render without overflow on narrow mobile viewport',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final client = _createClient(
          _MockHttpClient((_, _) async => _jsonResponse([])),
        );
        final repo = _FakeAdminRepository(client: client);

        const reports = [
          AdminDocSnapshot('rep-mobile', {
            'id': 'rep-mobile',
            'reporter_id': 'u-rep',
            'reported_user_id': 'u-tgt',
            'reason': 'Inappropriate photos or content',
            'details': 'profile report | Offensive image in gallery',
            'status': 'pending',
            'created_at': '2026-12-10T10:30:00Z',
            'reported_user': {
              'id': 'u-tgt',
              'name': 'Mobile Target',
              'email': 'target@example.com',
              'bio': 'Mobile bio text',
               'age': 23,
               'photos': <String>[],
               'profile_picture': '',
               'is_email_verified': true,
               'is_banned': true,
               'is_ghost_mode': true,
             },
          }),
        ];

        await tester.pumpWidget(buildTestPortal(repo: repo, reports: reports));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('admin_portal_header')),
            matching: find.text('Admin'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('admin_portal_header')),
            matching: find.text('ADMIN'),
          ),
          findsNothing,
        );

        await tester.tap(find.text('Reports'));
        await tester.pumpAndSettle();

        expect(find.text('Offensive image in gallery'), findsOneWidget);
        expect(find.text('Mobile Target'), findsOneWidget);

        await tester.tap(find.text('Mobile Target'));
        await tester.pumpAndSettle();

        expect(find.byType(AdminUserProfileSheet), findsOneWidget);
        expect(find.text('Remove Verification'), findsOneWidget);
        expect(find.text('UNDERCOVER'), findsOneWidget);
        expect(find.text('GHOST MODE'), findsNothing);
      },
    );

    testWidgets(
      'Dismissing a report removes it immediately from the Reports section',
      (tester) async {
        tester.view.physicalSize = const Size(900, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final client = _createClient(
          _MockHttpClient((_, _) async => _jsonResponse([])),
        );
        final repo = _FakeAdminRepository(client: client);

        final reports = [
          const AdminDocSnapshot('rep-dismiss-1', {
            'id': 'rep-dismiss-1',
            'reporter_id': 'u-r1',
            'reported_user_id': 'u-t1',
            'reason': 'Spam or scam',
            'details': 'profile report | Suspicious promo spam',
            'status': 'pending',
            'created_at': '2026-12-10T11:00:00Z',
            'reported_user': {
              'id': 'u-t1',
              'name': 'Spam Account',
              'email': 'spam@example.com',
              'age': 26,
              'gender': 'male',
            },
            'reporter_user': {
              'id': 'u-r1',
              'name': 'Reporter One',
              'email': 'r1@example.com',
              'age': 24,
              'gender': 'female',
            },
          }),
          const AdminDocSnapshot('rep-keep-2', {
            'id': 'rep-keep-2',
            'reporter_id': 'u-r2',
            'reported_user_id': 'u-t2',
            'reason': 'Harassment or bullying',
            'details': 'chat report: match-1 | Abusive chat messages',
            'status': 'pending',
            'created_at': '2026-12-10T10:00:00Z',
            'reported_user': {
              'id': 'u-t2',
              'name': 'Second Target',
              'email': 'second@example.com',
              'age': 28,
              'gender': 'female',
            },
            'reporter_user': {
              'id': 'u-r2',
              'name': 'Reporter Two',
              'email': 'r2@example.com',
              'age': 25,
              'gender': 'male',
            },
          }),
        ];

        await tester.pumpWidget(buildTestPortal(repo: repo, reports: reports));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('admin_portal_header')),
            matching: find.text('Admin'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('admin_portal_header')),
            matching: find.text('ADMIN'),
          ),
          findsNothing,
        );

        await tester.tap(find.text('Reports'));
        await tester.pumpAndSettle();

        expect(find.text('Suspicious promo spam'), findsOneWidget);
        expect(find.text('Abusive chat messages'), findsOneWidget);
        expect(find.text('All (2)'), findsOneWidget);
        expect(find.text('Pending (2)'), findsOneWidget);

        await tester.tap(find.widgetWithText(FButton, 'Dismiss').first);
        await tester.pumpAndSettle();

        expect(repo.reportStatusCalls, [
          (reportId: 'rep-dismiss-1', status: 'dismissed'),
        ]);
        expect(find.text('Suspicious promo spam'), findsNothing);
        expect(find.text('Abusive chat messages'), findsOneWidget);
        expect(find.text('All (1)'), findsOneWidget);
        expect(find.text('Pending (1)'), findsOneWidget);

        await tester.tap(find.widgetWithText(FButton, 'Dismiss'));
        await tester.pumpAndSettle();

        expect(repo.reportStatusCalls, [
          (reportId: 'rep-dismiss-1', status: 'dismissed'),
          (reportId: 'rep-keep-2', status: 'dismissed'),
        ]);
        expect(find.text('Abusive chat messages'), findsNothing);
        expect(find.text('All clear!'), findsOneWidget);
      },
    );
  });
}
