import 'package:campus_parking_desktop/app/app.dart';
import 'package:campus_parking_desktop/app/providers.dart';
import 'package:campus_parking_desktop/core/config/app_config.dart';
import 'package:campus_parking_desktop/core/config/roster_mode.dart';
import 'package:campus_parking_desktop/core/network/secure_session_store.dart';
import 'package:campus_parking_desktop/core/widgets/plate_badge.dart';
import 'package:campus_parking_desktop/core/widgets/ui/sentry_ui.dart';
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
    testWidgets('TopBar keeps clean local clock without UTC suffix and flat sidebar without section dividers', (tester) async {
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

      // Local Philippine time chip renders cleanly without UTC suffixes
      expect(find.byKey(const Key('topbar_local_clock')), findsOneWidget);
      expect(find.textContaining('UTC'), findsNothing);
      expect(find.textContaining('PHT'), findsNothing);
      expect(find.textContaining('Latest at'), findsNothing);
      expect(find.textContaining('synced'), findsNothing);

      // Flat sidebar: no OPERATIONS / DIRECTORY & FLEET / SYSTEM section headers
      expect(find.text('OPERATIONS'), findsNothing);
      expect(find.text('DIRECTORY & FLEET'), findsNothing);
      expect(find.text('SYSTEM'), findsNothing);

      // Actionable tactical map button navigates to Parking map
      final openMapBtn = find.byKey(const Key('overview_open_parking_map_btn'));
      expect(openMapBtn, findsOneWidget);
      await tester.tap(openMapBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280));
      expect(find.text('Parking map'), findsOneWidget);
    });

    testWidgets('Reports defaults to All reports and filters dynamically hide unrelated sections', (tester) async {
      tester.view.physicalSize = const Size(1600, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            devModeUnlockedProvider.overrideWith((ref) => true),
          ],
          child: const SentryDesktopApp(),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('persona_admin_chip')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280));

      // Local clock also stays visible alongside Demo badge in Demo mode
      expect(find.byKey(const Key('open_demo_controls_button')), findsOneWidget);
      expect(find.byKey(const Key('topbar_local_clock')), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav_tab_reports')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280));

      // Unified single filter bar has no Show/Hide toggle; all core filters show together
      expect(find.byKey(const Key('report_filters_toggle')), findsNothing);
      expect(find.byKey(const Key('report_selector')), findsOneWidget);
      expect(find.byKey(const Key('report_date_window_dropdown')), findsOneWidget);
      expect(find.byKey(const Key('report_lot_dropdown')), findsOneWidget);
      expect(find.byKey(const Key('report_role_dropdown')), findsOneWidget);

      // Default view shows all existing report sections without pre-filtering
      expect(find.text('Showing 9 of 9 reports'), findsOneWidget);
      expect(find.byKey(const Key('report_section_parking')), findsOneWidget);
      expect(find.byKey(const Key('report_section_users')), findsOneWidget);

      // Filtering by Lot B1 hides unrelated reports such as Users and keeps Parking visible
      await tester.tap(find.byKey(const Key('report_lot_dropdown')));
      await tester.pump();
      await tester.tap(find.text('B1').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('report_section_parking')), findsOneWidget);
      expect(find.byKey(const Key('report_section_users')), findsNothing);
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

    testWidgets(
        'Collapsible sidebar submenus eliminate SegmentTabs clutter and Overview drawer embeds interactive LotBlueprintCanvas',
        (tester) async {
      tester.view.physicalSize = const Size(1600, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            devModeUnlockedProvider.overrideWith((ref) => true),
          ],
          child: const SentryDesktopApp(),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('persona_admin_chip')));
      await tester.pump();

      // Login screen uses vertical stack: branding above sign-in fields
      expect(
        tester.getTopLeft(find.byKey(const Key('login_logo_hero'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const Key('login_username_field'))).dy,
        ),
      );

      await tester.tap(find.byKey(const Key('login_submit_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280));

      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
      }

      // Overview tactical lot inspection opens anchored popover with LotBlueprintCanvas
      await tester.tap(find.byKey(const Key('tactical_lot_B1')));
      await settle();
      expect(find.byType(LotBlueprintCanvas), findsOneWidget);
      expect(find.byTooltip('Close (Esc)'), findsOneWidget);
      expect(find.textContaining('Bay details'), findsNothing);
      final openFullMapBtn =
          find.byKey(const Key('overview_drawer_open_full_map_btn'));
      expect(openFullMapBtn, findsOneWidget);
      await tester.tap(openFullMapBtn);
      await settle();
      expect(find.byKey(const Key('parking_tab_B1')), findsOneWidget);
      expect(find.byType(SegmentTabs), findsNothing);

      // Parking Rules & Building Routing live inside Parking sidebar submenu
      await tester.ensureVisible(find.byKey(const Key('parking_tab_RULES')));
      await tester.tap(find.byKey(const Key('parking_tab_RULES')));
      await settle();
      expect(find.text('Parking rules'), findsWidgets);
      expect(find.byKey(const Key('parking_tab_B1')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('parking_subtab_map')));
      await tester.tap(find.byKey(const Key('parking_subtab_map')));
      await settle();
      expect(find.byKey(const Key('parking_tab_B1')), findsOneWidget);

      // Hovering a main sidebar tab must NOT auto-expand its submenu without a click
      await tester.ensureVisible(find.byKey(const Key('nav_tab_users')));
      final hoverMouse =
          await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(hoverMouse.removePointer);
      await hoverMouse.addPointer(location: Offset.zero);
      await hoverMouse.moveTo(
        tester.getCenter(find.byKey(const Key('nav_tab_users'))),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('users_subtab_0')), findsNothing);

      // Single-accordion sidebar collapses previous submenus when switching tabs via click
      await tester.tap(find.byKey(const Key('nav_tab_users')));
      await settle();
      expect(find.byKey(const Key('users_subtab_0')), findsOneWidget);
      expect(find.byKey(const Key('parking_subtab_map')), findsNothing);
      expect(find.textContaining('Page 1 of'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('users_subtab_2')));
      await tester.tap(find.byKey(const Key('users_subtab_2')));
      await settle();
      expect(find.byType(SegmentTabs), findsNothing);

      for (final pair in const [
        ('nav_tab_vehiclesRfid', 'vehicles_rfid_subtab_1'),
        ('nav_tab_guests', 'guests_subtab_1'),
        ('nav_tab_monitoring', 'monitoring_subtab_4'),
      ]) {
        await tester.ensureVisible(find.byKey(Key(pair.$1)));
        await tester.tap(find.byKey(Key(pair.$1)));
        await settle();
        await tester.ensureVisible(find.byKey(Key(pair.$2)));
        await tester.tap(find.byKey(Key(pair.$2)));
        await settle();
        expect(find.byType(SegmentTabs), findsNothing);
        expect(
          find.descendant(
            of: find.byType(ScreenScaffold),
            matching: find.byKey(Key(pair.$2)),
          ),
          findsNothing,
        );
      }

      // Leaving expandable tab to Overview collapses all submenus cleanly
      await tester.ensureVisible(find.byKey(const Key('nav_tab_dashboard')));
      await tester.tap(find.byKey(const Key('nav_tab_dashboard')));
      await settle();
      expect(find.byKey(const Key('monitoring_subtab_4')), findsNothing);
    });

    testWidgets(
        'Dynamic PlateBadge uniform width tightens to page content and scales for longer plates',
        (tester) async {
      late double shortPageWidth;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(builder: (context) {
              shortPageWidth = PlateBadge.measureUniformWidth(
                context,
                const [
                  (plateText: 'NJM3470', rfidUid: null),
                  (plateText: '797OPW', rfidUid: null),
                ],
                isCompact: true,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PlateBadge(
                    key: const Key('plate_long'),
                    plateText: 'NJM3470',
                    isCompact: true,
                    fixedWidth: shortPageWidth,
                  ),
                  PlateBadge(
                    key: const Key('plate_short'),
                    plateText: '797OPW',
                    isCompact: true,
                    fixedWidth: shortPageWidth,
                  ),
                ],
              );
            }),
          ),
        ),
      );
      expect(shortPageWidth, lessThan(130.0));
      expect(
        tester.getSize(find.byKey(const Key('plate_long'))).width,
        equals(shortPageWidth),
      );
      expect(
        tester.getSize(find.byKey(const Key('plate_short'))).width,
        equals(shortPageWidth),
      );

      late double expandedPageWidth;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(builder: (context) {
              expandedPageWidth = PlateBadge.measureUniformWidth(
                context,
                const [
                  (plateText: 'NJM3470', rfidUid: null),
                  (plateText: '797OPW', rfidUid: null),
                  (plateText: 'ABC-123456', rfidUid: null),
                ],
                isCompact: true,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PlateBadge(
                    key: const Key('plate_expanded_long'),
                    plateText: 'ABC-123456',
                    isCompact: true,
                    fixedWidth: expandedPageWidth,
                  ),
                  PlateBadge(
                    key: const Key('plate_expanded_short'),
                    plateText: '797OPW',
                    isCompact: true,
                    fixedWidth: expandedPageWidth,
                  ),
                ],
              );
            }),
          ),
        ),
      );
      expect(expandedPageWidth, greaterThan(shortPageWidth));
      expect(
        tester.getSize(find.byKey(const Key('plate_expanded_long'))).width,
        equals(expandedPageWidth),
      );
      expect(
        tester.getSize(find.byKey(const Key('plate_expanded_short'))).width,
        equals(expandedPageWidth),
      );
    });
  });
}
