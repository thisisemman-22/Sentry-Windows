import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:campus_parking_desktop/app/app.dart';
import 'package:campus_parking_desktop/app/desktop_shell.dart';
import 'package:campus_parking_desktop/app/providers.dart';
import 'package:campus_parking_desktop/core/config/app_config.dart';
import 'package:campus_parking_desktop/core/config/roster_mode.dart';
import 'package:campus_parking_desktop/core/network/api_client.dart';
import 'package:campus_parking_desktop/core/network/api_envelope.dart';
import 'package:campus_parking_desktop/core/network/secure_session_store.dart';
import 'package:campus_parking_desktop/core/network/ws_client.dart';
import 'package:campus_parking_desktop/core/widgets/ui/sentry_ui.dart';
import 'package:campus_parking_desktop/features/access_logs/data/access_logs_repository.dart';
import 'package:campus_parking_desktop/features/access_logs/presentation/report_export_dialog.dart';
import 'package:campus_parking_desktop/shared/fixtures/scenario_simulator.dart';
import 'package:campus_parking_desktop/shared/fixtures/synthetic_fixtures.dart';
import 'package:campus_parking_desktop/shared/models/auth_models.dart';
import 'package:campus_parking_desktop/shared/models/parking_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _BinaryMockAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) responder;

  _BinaryMockAdapter(this.responder);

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

void main() {
  Future<void> pumpFrameSettle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
  }

  group('Lots B1–B5 Surveyed Models & Configurable Zone Labels', () {
    test('B1–B5 fixture counts, 127-bay layout & B3-L10 PWD flag match updated SVG plans', () {
      final spaces = SentryFixtures.buildInitialSpaces();
      final b1 = spaces.where((s) => s.lotCode == 'B1').toList();
      final b2 = spaces.where((s) => s.lotCode == 'B2').toList();
      final b3 = spaces.where((s) => s.lotCode == 'B3').toList();
      final b4 = spaces.where((s) => s.lotCode == 'B4').toList();
      final b5 = spaces.where((s) => s.lotCode == 'B5').toList();

      // Lot B1 (CET): 50 formal = L1–L21 (21) + R1–R19 (19) car + M1–M10 (10) moto
      expect(b1.length, 50);
      expect(b1.where((s) => s.isFormalAllocatableBay).length, 50);
      expect(b1.where((s) => s.compatibility == 'car_only').length, 40);
      expect(b1.where((s) => s.compatibility == 'motorcycle_only').length, 10);

      // Lot B2 (STEER Hub): 27 formal car bays = L1–L11 + M1–M5 + R1–R11
      expect(b2.length, 27);
      expect(b2.where((s) => s.isFormalAllocatableBay).length, 27);
      expect(b2.where((s) => s.compatibility == 'car_only').length, 27);
      expect(b2.where((s) => s.compatibility == 'motorcycle_only').length, 0);

      // Lot B3 (Sparta Gym): 23 formal car bays = L1–L10 (incl. PWD L10) + M1–M4 + R1–R9
      expect(b3.length, 23);
      expect(b3.where((s) => s.isFormalAllocatableBay).length, 23);
      expect(b3.where((s) => s.compatibility == 'car_only').length, 23);
      final l10 = b3.firstWhere((s) => s.spaceCode == 'B3-L10');
      expect(l10.isAccessiblePwd, isTrue);

      // Lot B4 (Albert Einstein Building): 27 formal = M1–M9 (9 moto) + L1–L8 + R1–R10 (18 car)
      expect(b4.length, 27);
      expect(b4.where((s) => s.isFormalAllocatableBay).length, 27);
      expect(b4.where((s) => s.compatibility == 'car_only').length, 18);
      expect(b4.where((s) => s.compatibility == 'motorcycle_only').length, 9);

      // Lot B5: Overflow Lot (8 demo pooled spaces)
      expect(b5.length, 8);

      // Configurable display name override from backend `zone_name`
      final customSpace = SpaceDto.fromJson({
        'space_id': '30000000-0000-4000-8000-000000000999',
        'space_code': 'B4-C01',
        'lot_code': 'B4',
        'zone_name': 'CET North Annex Lot',
        'compatibility': 'car_only',
        'physical_status': 'available',
        'allocation_status': 'unassigned',
      });
      final b4Meta =
          kCampusParkingLots.firstWhere((m) => m.lotCode == 'B4');
      expect(b4Meta.isSchematicPending, isFalse);
      expect(b4Meta.resolveName([customSpace]), 'CET North Annex Lot');
      expect(b4Meta.resolveName(const []), 'Albert Einstein Building');
    });

    test('computeLotSummaries produces B1–B5 totals matching 127 formal bays', () {
      final wsCoord = WsInvalidationCoordinator();
      final ctrl = SentryScenarioController(
        initialRosterMode: RosterMode.classDemo,
        wsCoordinator: wsCoord,
      );
      final summaries = ctrl.state.computeLotSummaries();
      expect(summaries.map((s) => s.lotCode).toList(), [
        'B1',
        'B2',
        'B3',
        'B4',
        'B5',
      ]);
      expect(summaries[0].totalSpaces, 50);
      expect(summaries[1].totalSpaces, 27);
      expect(summaries[2].totalSpaces, 23);
      expect(summaries[3].totalSpaces, 27);
      expect(summaries[3].isSchematicPending, isFalse);
      expect(summaries[4].isOverflow, isTrue);
      wsCoord.dispose();
    });
  });

  group('Lots B1–B5 Blueprint UI & Inspector Drawer', () {
    testWidgets('Navigates B1–B5 blueprints matching 1.svg–4.svg, renders PWD B3-L10 / B5 Overflow, and opens Bay Inspector', (tester) async {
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
      await pumpFrameSettle(tester);

      await tester.tap(find.byKey(const Key('persona_admin_chip')));
      await pumpFrameSettle(tester);
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await pumpFrameSettle(tester);

      await tester.tap(find.byKey(const Key('nav_tab_parking')));
      await pumpFrameSettle(tester);

      // B1 renders all 50 bays (L1–L21, R1–R19, M1–M10) + opens Bay Inspector
      expect(find.byKey(const Key('bay_card_B1-L21')), findsOneWidget);
      expect(find.byKey(const Key('bay_card_B1-R19')), findsOneWidget);
      expect(find.byKey(const Key('bay_card_B1-M10')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('bay_card_B1-L1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('bay_card_B1-L1')));
      await pumpFrameSettle(tester);
      expect(find.text('Bay B1-L1 Inspector'), findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await pumpFrameSettle(tester);

      // B2 renders L11, M5 parallel car bay, R11
      await tester.ensureVisible(find.byKey(const Key('parking_tab_B2')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('parking_tab_B2')));
      await pumpFrameSettle(tester);
      expect(find.byKey(const Key('bay_card_B2-L11')), findsOneWidget);
      expect(find.byKey(const Key('bay_card_B2-M5')), findsOneWidget);
      expect(find.byKey(const Key('bay_card_B2-R11')), findsOneWidget);

      // B3 renders PWD badge on L10 + parallel M4 + R9
      await tester.ensureVisible(find.byKey(const Key('parking_tab_B3')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('parking_tab_B3')));
      await pumpFrameSettle(tester);
      expect(find.byKey(const Key('bay_card_B3-L10')), findsOneWidget);
      expect(find.text('PWD'), findsOneWidget);
      expect(find.byKey(const Key('bay_card_B3-M4')), findsOneWidget);
      expect(find.byKey(const Key('bay_card_B3-R9')), findsOneWidget);

      // B4 renders Albert Einstein schematic (M1–M9 moto strip, L1–L8, R1–R10)
      await tester.ensureVisible(find.byKey(const Key('parking_tab_B4')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('parking_tab_B4')));
      await pumpFrameSettle(tester);
      expect(find.textContaining('Schematic pending'), findsNothing);
      expect(find.byKey(const Key('bay_card_B4-M9')), findsOneWidget);
      expect(find.byKey(const Key('bay_card_B4-L8')), findsOneWidget);
      expect(find.byKey(const Key('bay_card_B4-R10')), findsOneWidget);

      // B5 shows Overflow Zone pill & aggregate card (no individual slots)
      await tester.ensureVisible(find.byKey(const Key('parking_tab_B5')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('parking_tab_B5')));
      await pumpFrameSettle(tester);
      expect(find.text('Overflow Zone'), findsOneWidget);
      expect(
        find.byKey(const Key('lot_b5_overflow_aggregate_card')),
        findsOneWidget,
      );
    });

    testWidgets(
      'Lot B1 hides static Manual Control pill and toggles manual occupied/available state cleanly',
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
        await pumpFrameSettle(tester);

        await tester.tap(find.byKey(const Key('persona_admin_chip')));
        await pumpFrameSettle(tester);
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await pumpFrameSettle(tester);

        await tester.tap(find.byKey(const Key('nav_tab_parking')));
        await pumpFrameSettle(tester);

        // Static non-interactive pill must not be rendered on Lot B1.
        expect(find.text('Manual Control (Admin)'), findsNothing);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DesktopShell)),
        );

        // Open occupied bay B1-L2 and toggle it to available, then back to occupied.
        await tester.ensureVisible(find.byKey(const Key('bay_card_B1-L2')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('bay_card_B1-L2')));
        await pumpFrameSettle(tester);

        expect(find.text('Lot B1 (CET) manual slot controls'), findsOneWidget);
        expect(find.text('Lot B1 (CIT) manual slot controls'), findsNothing);
        expect(find.text('Mark Manually Available'), findsOneWidget);
        final toggleFinder =
            find.byKey(const Key('b1_manual_status_toggle_B1-L2'));
        await tester.ensureVisible(toggleFinder);
        await tester.pump();
        await tester.tap(toggleFinder);
        await pumpFrameSettle(tester);

        final availableSpace = container
            .read(sentryScenarioProvider)
            .spaces
            .firstWhere((s) => s.spaceCode == 'B1-L2');
        expect(availableSpace.physicalStatus, 'available');
        expect(availableSpace.allocationStatus, 'unassigned');
        expect(availableSpace.isTrulyAvailableForAllocation, isTrue);
        expect(find.text('Mark Manually Occupied'), findsOneWidget);

        await tester.ensureVisible(toggleFinder);
        await tester.pump();
        await tester.tap(toggleFinder);
        await pumpFrameSettle(tester);

        final occupiedSpace = container
            .read(sentryScenarioProvider)
            .spaces
            .firstWhere((s) => s.spaceCode == 'B1-L2');
        expect(occupiedSpace.physicalStatus, 'occupied');
        expect(occupiedSpace.allocationStatus, 'assigned');
        expect(occupiedSpace.hasOccupancyConflict, isFalse);
        expect(find.text('Mark Manually Available'), findsOneWidget);

        // Close inspector and verify motorcycle bay B1-M1 uses plain label.
        await tester.tapAt(const Offset(4, 4));
        await pumpFrameSettle(tester);
        await tester.ensureVisible(find.byKey(const Key('bay_card_B1-M1')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('bay_card_B1-M1')));
        await pumpFrameSettle(tester);
        expect(find.text('Motorcycle only'), findsOneWidget);
        expect(find.text('motorcycle_only'), findsNothing);
      },
    );

    testWidgets(
      'StatusPill ignores empty labels and ScreenScaffold scrolls without ScrollPosition errors',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ScreenScaffold(
                children: [
                  const StatusPill(label: '   ', tone: PillTone.err),
                  for (var i = 0; i < 40; i++)
                    SizedBox(height: 60, child: Text('Row $i')),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('   '), findsNothing);
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('CSV & PDF Report Export Service, Endpoint & UI', () {
    test('LocalReportGenerator emits RFC-4180 CSV and valid %PDF-1.4 binary across all scopes', () {
      final wsCoord = WsInvalidationCoordinator();
      final ctrl = SentryScenarioController(
        initialRosterMode: RosterMode.classDemo,
        wsCoordinator: wsCoord,
      );
      final fromUtc = DateTime.utc(2026, 11, 24, 0, 0);
      final toUtc = DateTime.utc(2026, 11, 24, 23, 59);

      for (final scope in ReportExportScope.values) {
        final csvBytes = LocalReportGenerator.generateCsvBytes(
          scope: scope,
          state: ctrl.state,
          dateFromUtc: fromUtc,
          dateToUtc: toUtc,
        );
        final csvStr = utf8.decode(csvBytes);
        expect(csvStr, contains('# SENTRY Report'));
        expect(csvStr, contains(scope.label));

        final pdfBytes = LocalReportGenerator.generatePdfBytes(
          scope: scope,
          state: ctrl.state,
          dateFromUtc: fromUtc,
          dateToUtc: toUtc,
        );
        final pdfStr = latin1.decode(pdfBytes);
        expect(pdfStr.startsWith('%PDF-1.4\n'), isTrue);
        expect(pdfStr, contains('/BaseFont /Helvetica'));
        expect(pdfStr, contains('xref'));
        expect(pdfStr.endsWith('%%EOF'), isTrue);
      }
      wsCoord.dispose();
    });

    test('AccessLogsRepository.exportReportReal hits GET /api/v1/reports/export and fails closed on API error', () async {
      const cfg = AppConfig(
        appEnv: 'production',
        dataSource: DataSourceMode.real,
        initialRosterMode: RosterMode.contractSynthetic,
        apiBaseUrl: 'https://sentry.batstate-u.example',
        wsBaseUrl: 'wss://sentry.batstate-u.example/api/v1/ws/updates',
        requestTimeoutMs: 5000,
        displayTimezone: 'Asia/Manila',
      );
      final store = InMemorySessionStore();
      bool returnError = false;
      RequestOptions? seenRequest;

      final dio = Dio(BaseOptions(baseUrl: cfg.apiBaseUrl));
      dio.httpClientAdapter = _BinaryMockAdapter((options) async {
        seenRequest = options;
        if (returnError) {
          return ResponseBody.fromString(
            jsonEncode({
              'ok': false,
              'error': {
                'code': 'ACCESS_DENIED',
                'message': 'Audit logs report requires administrator role.',
              },
              'meta': {
                'request_id': 'req-export-403',
                'timestamp': '2026-11-24T03:00:00Z',
              },
            }),
            403,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromBytes(
          utf8.encode('visit_code,status\r\nVS07,active\r\n'),
          200,
          headers: {
            Headers.contentTypeHeader: ['text/csv'],
            'x-request-id': ['req-export-200'],
          },
        );
      });

      final repo = AccessLogsRepository(
        apiClient: ApiClient(config: cfg, sessionStore: store, dio: dio),
      );
      final okRes = await repo.exportReportReal(
        format: 'csv',
        scope: 'campus_visits',
        dateFromUtc: DateTime.utc(2026, 11, 24, 0, 0),
        dateToUtc: DateTime.utc(2026, 11, 24, 12, 0),
      );
      expect(seenRequest?.path, '/api/v1/reports/export');
      expect(seenRequest?.queryParameters['format'], 'csv');
      expect(seenRequest?.queryParameters['scope'], 'campus_visits');
      expect(okRes.ok, isTrue);
      expect(utf8.decode(okRes.data!), contains('VS07,active'));

      returnError = true;
      final errRes = await repo.exportReportReal(
        format: 'pdf',
        scope: 'audit_logs',
        dateFromUtc: DateTime.utc(2026, 11, 24, 0, 0),
        dateToUtc: DateTime.utc(2026, 11, 24, 12, 0),
      );
      expect(errRes.ok, isFalse);
      expect(errRes.error?.code, ErrorCatalog.accessDenied);
      expect(errRes.error?.httpStatus, 403);
    });

    testWidgets('Export Report enforces Guard vs Admin scope visibility and saves CSV & PDF bytes', (tester) async {
      tester.view.physicalSize = const Size(1600, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? savedName;
      Uint8List? savedBytes;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            devModeUnlockedProvider.overrideWith((_) => true),
            reportSaveFileOverrideProvider.overrideWith((_) {
              return (name, bytes) async {
                savedName = name;
                savedBytes = bytes;
                return 'C:\\temp\\$name';
              };
            }),
          ],
          child: const SentryDesktopApp(),
        ),
      );
      await pumpFrameSettle(tester);

      // 1. Guard signs in -> open Export dialog -> Audit Logs hidden -> saves CSV
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await pumpFrameSettle(tester);

      unawaited(
        showReportExportDialog(
          tester.element(find.byType(DesktopShell)),
          initialFormat: ReportExportFormat.csv,
          initialScope: ReportExportScope.parkingUtilization,
        ),
      );
      await pumpFrameSettle(tester);

      expect(find.byKey(const Key('export_scope_audit_logs')), findsNothing);
      await tester.tap(find.byKey(const Key('export_confirm_button')));
      await pumpFrameSettle(tester);

      expect(savedName, 'sentry_parking_utilization.csv');
      expect(utf8.decode(savedBytes!), contains('B1'));
      expect(utf8.decode(savedBytes!), contains('B5'));

      // 2. Switch to Admin -> verify Audit Logs scope is visible -> save PDF
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DesktopShell)),
      );
      await container
          .read(authControllerProvider.notifier)
          .switchDemoPersona(UserRole.administrator);
      await pumpFrameSettle(tester);

      await tester.tap(find.byKey(const Key('nav_tab_monitoring')));
      await pumpFrameSettle(tester);
      await tester.tap(find.byKey(const Key('monitoring_subtab_2')));
      await pumpFrameSettle(tester);

      await tester.tap(find.byKey(const Key('access_logs_export_report_button')));
      await pumpFrameSettle(tester);
      await tester.tap(find.byKey(const Key('export_menu_pdf')));
      await pumpFrameSettle(tester);

      expect(find.byKey(const Key('export_scope_audit_logs')), findsOneWidget);
      await tester.tap(find.byKey(const Key('export_scope_audit_logs')));
      await pumpFrameSettle(tester);
      await tester.tap(find.byKey(const Key('export_confirm_button')));
      await pumpFrameSettle(tester);

      expect(savedName, 'sentry_audit_logs.pdf');
      expect(latin1.decode(savedBytes!).startsWith('%PDF-1.4\n'), isTrue);
    });
  });
}
