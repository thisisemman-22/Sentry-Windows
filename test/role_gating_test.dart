import 'dart:convert';
import 'dart:typed_data';
import 'package:campus_parking_desktop/app/app.dart';
import 'package:campus_parking_desktop/app/desktop_shell.dart';
import 'package:campus_parking_desktop/app/providers.dart';
import 'package:campus_parking_desktop/core/config/app_config.dart';
import 'package:campus_parking_desktop/core/config/roster_mode.dart';
import 'package:campus_parking_desktop/core/network/api_client.dart';
import 'package:campus_parking_desktop/core/network/secure_session_store.dart';
import 'package:campus_parking_desktop/features/authentication/data/auth_repository.dart';
import 'package:campus_parking_desktop/shared/fixtures/synthetic_fixtures.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RoleMockAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) responder;
  _RoleMockAdapter(this.responder);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      responder(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, {int statusCode = 200}) => ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 280));
  }

  Future<void> tapKey(WidgetTester tester, String keyName) async {
    final finder = find.byKey(Key(keyName));
    expect(finder, findsOneWidget, reason: 'Expected widget Key($keyName)');
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  group('Contract 1.1.0 Strict Role Gating (Desktop = guard + administrator only)', () {
    test(
      'Rejects student, faculty, staff, and guest logins on Desktop, calls POST /api/v1/auth/logout, and clears tokens',
      () async {
        const cfg = AppConfig(
          appEnv: 'production',
          dataSource: DataSourceMode.real,
          initialRosterMode: RosterMode.contractSynthetic,
          apiBaseUrl: 'http://127.0.0.1:8765',
          wsBaseUrl: 'ws://127.0.0.1:8765/api/v1/ws/updates',
          requestTimeoutMs: 5000,
          displayTimezone: 'Asia/Manila',
        );

        for (final mobileRole in const ['student', 'faculty', 'staff', 'guest']) {
          final store = InMemorySessionStore();
          bool logoutCalled = false;
          final dio = Dio(BaseOptions(baseUrl: cfg.apiBaseUrl));
          dio.httpClientAdapter = _RoleMockAdapter((options) async {
            if (options.path == '/api/v1/auth/login') {
              return _json({
                'ok': true,
                'data': {
                  'access_token': 'tok-mobile-$mobileRole',
                  'refresh_token': 'ref-mobile-$mobileRole',
                  'token_type': 'bearer',
                  'access_expires_at': '2026-12-01T10:00:00Z',
                  'refresh_expires_at': '2026-12-02T10:00:00Z',
                },
                'error': null,
                'meta': {
                  'request_id': '90000000-0000-4000-8000-000000000101',
                  'timestamp': '2026-11-30T03:00:00Z',
                  'contract_version': '1.1.0',
                  'idempotent_replay': false,
                },
              });
            }
            if (options.path == '/api/v1/me') {
              return _json({
                'ok': true,
                'data': {
                  'id': '10000000-0000-4000-8000-000000000901',
                  'display_code': 'M001',
                  'full_name': 'Mobile User ($mobileRole)',
                  'role': mobileRole,
                  'building': null,
                  'email': '$mobileRole@g.batstate-u.edu.ph',
                  'authorized_vehicles': const [],
                },
                'error': null,
                'meta': {
                  'request_id': '90000000-0000-4000-8000-000000000102',
                  'timestamp': '2026-11-30T03:00:00Z',
                  'contract_version': '1.1.0',
                  'idempotent_replay': false,
                },
              });
            }
            if (options.path == '/api/v1/auth/logout') {
              logoutCalled = true;
              return _json({
                'ok': true,
                'data': null,
                'error': null,
                'meta': {
                  'request_id': '90000000-0000-4000-8000-000000000103',
                  'timestamp': '2026-11-30T03:00:00Z',
                  'contract_version': '1.1.0',
                  'idempotent_replay': false,
                },
              });
            }
            return _json({'ok': false}, statusCode: 404);
          });

          final authRepo = AuthRepository(
            apiClient: ApiClient(config: cfg, sessionStore: store, dio: dio),
          );
          final controller = AuthController(
            config: cfg,
            sessionStore: store,
            authRepository: authRepo,
          );

          final ok = await controller.signIn(
            identifier: '$mobileRole@g.batstate-u.edu.ph',
            password: 'ValidPassword123!',
          );
          expect(ok, isFalse, reason: '$mobileRole must be rejected on Desktop');
          expect(logoutCalled, isTrue, reason: 'Must call POST /api/v1/auth/logout for $mobileRole');
          expect(await store.readSession(), isNull, reason: 'Tokens must be cleared for $mobileRole');
          expect(
            controller.state.errorBanner,
            contains('SENTRY Mobile Application'),
          );
        }
      },
    );

    testWidgets(
      'Guard sees strictly the 5 Guard screens (Review Queue, Monitor, Guest Check, Manual Entry, Overdue Guest Cars)',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              devModeUnlockedProvider.overrideWith((_) => true),
            ],
            child: const SentryDesktopApp(),
          ),
        );
        await settle(tester);

        await tapKey(tester, 'persona_guard_chip');
        await tapKey(tester, 'login_submit_button');

        expect(find.byType(DesktopShell), findsOneWidget);

        // Strictly 5 Guard screens visible
        for (final key in const [
          'nav_tab_guardReviewQueue',
          'nav_tab_guardMonitor',
          'nav_tab_guardGuestCheck',
          'nav_tab_guardManualEntry',
          'nav_tab_guardOverdueGuests',
        ]) {
          expect(find.byKey(Key(key)), findsOneWidget);
        }

        // Zero Admin tabs visible
        for (final adminKey in const [
          'nav_tab_dashboard',
          'nav_tab_users',
          'nav_tab_vehiclesRfid',
          'nav_tab_parking',
          'nav_tab_guests',
          'nav_tab_monitoring',
          'nav_tab_reports',
          'nav_tab_announcements',
          'nav_tab_audit',
          'nav_tab_settings',
        ]) {
          expect(find.byKey(Key(adminKey)), findsNothing);
        }
      },
    );

    testWidgets(
      'Admin sees 9 live Contract 1.1.0 tabs (no dead Announcements tab) and sees Review Cases read-only',
      (tester) async {
        tester.view.physicalSize = const Size(1600, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              devModeUnlockedProvider.overrideWith((_) => true),
            ],
            child: const SentryDesktopApp(),
          ),
        );
        await settle(tester);

        await tapKey(tester, 'persona_admin_chip');
        await tapKey(tester, 'login_submit_button');

        for (final liveAdminKey in const [
          'nav_tab_dashboard',
          'nav_tab_users',
          'nav_tab_vehiclesRfid',
          'nav_tab_parking',
          'nav_tab_guests',
          'nav_tab_monitoring',
          'nav_tab_reports',
          'nav_tab_audit',
          'nav_tab_settings',
        ]) {
          expect(find.byKey(Key(liveAdminKey)), findsOneWidget);
        }

        // Announcements tab MUST NOT exist in visible Admin navigation (0 /announcements routes in Contract 1.1.0)
        expect(find.byKey(const Key('nav_tab_announcements')), findsNothing);

        // Admin sees Monitoring -> Review Cases strictly read-only
        await tapKey(tester, 'nav_tab_monitoring');
        await tapKey(tester, 'monitoring_subtab_1');
        expect(find.byKey(const Key('resolved_by_guards_badge')), findsOneWidget);

        final approveBtn = tester.widget<FilledButton>(
          find.byKey(const Key('guard_review_approve_button')),
        );
        expect(approveBtn.onPressed, isNull);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DesktopShell)),
        );
        final adminResolveAttempt = container
            .read(sentryScenarioProvider.notifier)
            .submitGuardReview(
              reviewCaseId: 'RV-105',
              action: 'approve',
              reason: 'Admin cannot resolve guard review cases',
              expectedAttemptVersion: 1,
              actor: SentryFixtures.adminOperator,
            );
        expect(adminResolveAttempt.ok, isFalse);
        expect(adminResolveAttempt.error?.httpStatus, 403);
      },
    );
  });
}
