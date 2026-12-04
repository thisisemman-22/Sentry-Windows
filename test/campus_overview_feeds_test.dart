import 'package:campus_parking_desktop/app/providers.dart';
import 'package:campus_parking_desktop/core/network/api_envelope.dart';
import 'package:campus_parking_desktop/core/network/secure_session_store.dart';
import 'package:campus_parking_desktop/features/monitoring/data/admin_monitoring_repository.dart';
import 'package:campus_parking_desktop/features/overview/presentation/overview_screen.dart';
import 'package:campus_parking_desktop/features/parking_management/data/parking_repository.dart';
import 'package:campus_parking_desktop/features/parking_management/presentation/lot_blueprint_canvas.dart';
import 'package:campus_parking_desktop/shared/fixtures/synthetic_fixtures.dart';
import 'package:campus_parking_desktop/shared/models/auth_models.dart';
import 'package:campus_parking_desktop/shared/models/contract_1_1_0_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Slots extends Fake implements ParkingRepository {
  final offsets = <int>[];
  @override
  Future<ApiEnvelope<AdminParkingSlotsListDto>> listAdminSlots(
      {String? lotCode, int? limit, int? offset}) async {
    final start = offset ?? 0;
    offsets.add(start);
    final slots = Contract110Constants.buildOfficial127PlanSlots();
    return ApiEnvelope.success(AdminParkingSlotsListDto(
        total: slots.length,
        limit: limit!,
        offset: start,
        slots: slots.skip(start).take(limit).toList()));
  }
}

class _Activity extends Fake implements AdminMonitoringRepository {
  @override
  Future<ApiEnvelope<Map<String, dynamic>>> listHistory(
          {String? direction, String? q, int? limit, int? offset}) async =>
      ApiEnvelope.success({'events': []});
  @override
  Future<ApiEnvelope<AdminPendingReviewsListDto>> listPendingReviews(
          {int? limit, int? offset}) async =>
      ApiEnvelope.success(const AdminPendingReviewsListDto(
          total: 0, limit: 50, offset: 0, reviews: []));
}

void main() {
  testWidgets(
      'Authenticated live feeds page all slots, distinguish empty queues and inspect B4 in place',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final parking = _Slots();
    final now = DateTime.utc(2026, 12, 1);
    final session = SessionDto(
        sessionId: 'fixture',
        accessToken: 'fixture',
        refreshToken: 'fixture',
        issuedAtUtc: now,
        expiresAtUtc: now.add(const Duration(hours: 1)),
        profile: SentryFixtures.adminOperator);
    await tester.pumpWidget(ProviderScope(overrides: [
      authControllerProvider.overrideWith((ref) => AuthController(
          config: ref.read(appConfigProvider),
          sessionStore: InMemorySessionStore())
        ..state = AuthState(session: session)),
      parkingRepositoryProvider.overrideWithValue(parking),
      adminMonitoringRepositoryProvider.overrideWithValue(_Activity()),
    ], child: const MaterialApp(home: Scaffold(body: OverviewScreen()))));
    await tester.pumpAndSettle();
    expect(parking.offsets, [0, 100]);
    expect(find.text('127'), findsOneWidget);
    expect(find.text('Queue clear'), findsOneWidget);
    expect(find.text('No recent activity'), findsOneWidget);
    expect(find.byKey(const Key('dashboard_system_health_card')).hitTestable(),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('tactical_lot_B4')));
    await tester.pumpAndSettle();
    expect(find.byType(LotBlueprintCanvas), findsOneWidget);
    expect(find.byKey(const Key('bay_card_B4-L1')), findsOneWidget);
    expect(find.byKey(const Key('overview_drawer_open_full_map_btn')),
        findsOneWidget);
    await tester.tap(find.byTooltip('Close (Esc)'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('directory_B5')), findsNothing);
    expect(find.byKey(const Key('tactical_lot_B5')).hitTestable(), findsOneWidget);
    final b1Avail = find.byKey(const Key('tactical_lot_availability_B1'));
    expect(b1Avail, findsOneWidget);
    expect(
      find.descendant(of: b1Avail, matching: find.textContaining('free')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
