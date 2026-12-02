import 'package:campus_parking_desktop/app/app.dart';
import 'package:campus_parking_desktop/app/providers.dart';
import 'package:campus_parking_desktop/core/config/app_config.dart';
import 'package:campus_parking_desktop/core/config/roster_mode.dart';
import 'package:campus_parking_desktop/core/network/secure_session_store.dart';
import 'package:campus_parking_desktop/features/parking_management/presentation/lot_blueprint_canvas.dart';
import 'package:campus_parking_desktop/shared/fixtures/synthetic_fixtures.dart';
import 'package:campus_parking_desktop/shared/models/auth_models.dart';
import 'package:campus_parking_desktop/shared/models/parking_models.dart';
import 'package:campus_parking_desktop/shared/models/spec_2026_models.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('Contract 1.1.0 DTO Parser Alignment', () {
    test('DeadLetterItemDto parses Contract 1.1.0 and legacy payloads cleanly', () {
      final contractDto = DeadLetterItemDto.fromJson({
        'handoff_id': 'hf-9001',
        'attempt_id': 'att-12',
        'direction': 'entry',
        'gate_id': 'P5G-ENTRY-01',
        'attempt_state': 'handoff_dead_letter',
        'delivery_count': 5,
        'finalized_at': '2026-12-01T10:00:00Z',
        'dead_at': '2026-12-01T10:05:00Z',
      });
      expect(contractDto.id, 'hf-9001');
      expect(contractDto.channel, 'handoff_entry');
      expect(contractDto.recipient, 'P5G-ENTRY-01');
      expect(contractDto.eventType, 'handoff_dead_letter');
      expect(contractDto.attempts, 5);
      expect(contractDto.status, 'failed');
      expect(contractDto.failedAtUtc, DateTime.utc(2026, 12, 1, 10, 5));

      final legacyDto = DeadLetterItemDto.fromJson({
        'id': 'DLQ-1',
        'channel': 'email',
        'recipient': 'guard@example.test',
        'event_type': 'password_reset',
        'error_message': 'Timeout',
        'attempts': 2,
        'failed_at': '2026-12-01T08:00:00Z',
        'status': 'resolved',
      });
      expect(legacyDto.id, 'DLQ-1');
      expect(legacyDto.attempts, 2);
      expect(legacyDto.status, 'resolved');
    });

    test('SystemHealthDto derives healthy and degraded states from Contract 1.1.0 schema', () {
      final healthy = SystemHealthDto.fromJson({
        'checked_at': '2026-12-01T11:30:00Z',
        'database': {'ok': true, 'latency_ms': 0.7},
        'runners': [
          {'runner': 'finalizer', 'status': 'ok', 'state': 'active', 'enabled': true},
        ],
      });
      expect(healthy.overallStatus, 'healthy');
      expect(healthy.schedulerStatus, 'running');
      expect(healthy.updatedAtUtc, DateTime.utc(2026, 12, 1, 11, 30));

      final degraded = SystemHealthDto.fromJson({
        'checked_at': '2026-12-01T11:31:00Z',
        'database': {'ok': true, 'latency_ms': 1.2},
        'runners': [
          {'runner': 'finalizer', 'status': 'error', 'state': 'stale', 'enabled': true},
        ],
      });
      expect(degraded.overallStatus, 'degraded');
      expect(degraded.schedulerStatus, 'degraded');
    });

    test('BackendSystemSettingsDto extracts Contract 1.1.0 document and session_lifetimes', () {
      final settings = BackendSystemSettingsDto.fromJson({
        'version': 301,
        'document': {
          'display': {
            'campus_name': 'SENTRY Campus',
            'dashboard_refresh_seconds': 5,
            'timezone': 'Asia/Manila',
            'default_map_lot': 'B2',
          },
        },
        'updated_at': '2026-12-01T09:00:00Z',
        'read_only': {
          'session_lifetimes': {
            'student': {'access_token_minutes': 15, 'refresh_token_days': 7},
          },
        },
      });
      expect(settings.contractVersion, '1.1.0');
      expect(settings.accessSessionMinutes, 15);
      expect(settings.refreshSessionHours, 168);
      expect(settings.databaseConnected, isTrue);
    });
  });

  group('UI Revamp Behavioral Invariants', () {
    testWidgets('TopBar renders strictly one live UTC+8 clock and Overview opens Parking Map cleanly', (tester) async {
      tester.view.physicalSize = const Size(1600, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sessionStore = InMemorySessionStore();
      final now = DateTime.now().toUtc();
      await sessionStore.saveSession(
        SessionDto(
          sessionId: 'sess-clock-audit',
          accessToken: 'jwt-clock-audit',
          refreshToken: 'refresh-clock-audit',
          issuedAtUtc: now,
          expiresAtUtc: now.add(const Duration(hours: 8)),
          profile: SentryFixtures.adminOperator,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(sessionStore),
            authControllerProvider.overrideWith((ref) {
              return AuthController(
                config: const AppConfig(
                  appEnv: 'prod',
                  dataSource: DataSourceMode.real,
                  initialRosterMode: RosterMode.contractSynthetic,
                  apiBaseUrl: 'http://127.0.0.1:8765',
                  wsBaseUrl: 'ws://127.0.0.1:8765/api/v1/ws/updates',
                  requestTimeoutMs: 5000,
                  displayTimezone: 'Asia/Manila',
                ),
                sessionStore: sessionStore,
              )..state = AuthState(
                  session: SessionDto(
                    sessionId: 'sess-clock-audit',
                    accessToken: 'jwt-clock-audit',
                    refreshToken: 'refresh-clock-audit',
                    issuedAtUtc: now,
                    expiresAtUtc: now.add(const Duration(hours: 8)),
                    profile: SentryFixtures.adminOperator,
                  ),
                );
            }),
          ],
          child: const SentryDesktopApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280));

      // Strictly one UTC+8 clock rendered across the shell & overview
      expect(find.textContaining('UTC+8'), findsOneWidget);
      expect(find.textContaining('Latest at'), findsNothing);
      expect(find.textContaining('synced'), findsNothing);

      // Actionable tactical map button navigates to Parking map
      final openMapBtn = find.byKey(const Key('overview_open_parking_map_btn'));
      expect(openMapBtn, findsOneWidget);
      await tester.tap(openMapBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280));
      expect(find.text('Parking map'), findsOneWidget);
    });

    testWidgets('LotBlueprintCanvas passes plain mouse wheel scroll to page and zooms only on Ctrl+Scroll', (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final lotMeta = kCampusParkingLots.first;
      final spaces = SentryFixtures.buildInitialSpaces()
          .where((s) => s.lotCode == lotMeta.lotCode)
          .toList();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: scrollController,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LotBlueprintCanvas(
                    lotMeta: lotMeta,
                    lotSpaces: spaces,
                    selectedSpaceCode: null,
                    awaitingTelemetry: false,
                    topInset: 24.0,
                    onSelectSpace: (_) {},
                  ),
                  const SizedBox(height: 1200),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final canvasFinder = find.byType(LotBlueprintCanvas);
      expect(canvasFinder, findsOneWidget);
      final center = tester.getCenter(canvasFinder);

      // 1. Plain mouse wheel scrolls the outer page cleanly
      final plainScroll = PointerScrollEvent(
        position: center,
        scrollDelta: const Offset(0, 120),
      );
      tester.binding.handlePointerEvent(plainScroll);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(scrollController.offset, greaterThan(0));

      // 2. Ctrl + Mouse Wheel zooms the blueprint without scrolling the page
      scrollController.jumpTo(0);
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      addTearDown(() async {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      });

      final ctrlScroll = PointerScrollEvent(
        position: center,
        scrollDelta: const Offset(0, -120),
      );
      tester.binding.handlePointerEvent(ctrlScroll);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      expect(scrollController.offset, equals(0));
      final transformWidget = tester.widget<Transform>(
        find
            .descendant(
              of: canvasFinder,
              matching: find.byType(Transform),
            )
            .first,
      );
      expect(transformWidget.transform.getMaxScaleOnAxis(), greaterThan(1.01));
    });
  });
}
