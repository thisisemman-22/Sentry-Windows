import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_envelope.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../../shared/models/parking_models.dart';

/// Poll while the dashboard is open, with immediate refresh on live invalidations.
final _liveUpdates = Provider.autoDispose((ref) {
  final profile =
      ref.watch(authControllerProvider.select((auth) => auth.profile));
  if (profile?.role.isAdmin != true) {
    throw StateError('Administrator session ended');
  }
  final revision = ref.watch(campusOverviewRevisionProvider);
  final timer = Timer(const Duration(minutes: 1),
      () => ref.read(campusOverviewRevisionProvider.notifier).state++);
  ref.onDispose(timer.cancel);
  return revision;
});

T _data<T>(ApiEnvelope<T> response) {
  if (!response.ok || response.data == null) {
    throw StateError(response.error?.message ?? 'Feed unavailable');
  }
  return response.data as T;
}

final campusBaysProvider =
    FutureProvider.autoDispose<List<SpaceDto>>((ref) async {
  if (ref.watch(appConfigProvider).isMock) {
    final observed = ref.watch(sentryScenarioProvider.select((s) => s.spaces));
    final byCode = {for (final s in observed) s.spaceCode: s};
    return [
      for (final plan in Contract110Constants.buildOfficial127PlanSlots())
        plan.toSpaceDto().copyWith(
              physicalStatus:
                  byCode[plan.spaceCode]?.physicalStatus ?? 'unknown',
              allocationStatus: byCode[plan.spaceCode]?.allocationStatus,
              isStale: byCode[plan.spaceCode]?.isStale ?? true,
              isBayActive: byCode[plan.spaceCode]?.isBayActive ?? plan.active,
            ),
      ...observed.where((s) => s.lotCode == 'B5'),
    ];
  }
  ref.watch(_liveUpdates);
  final repo = ref.watch(parkingRepositoryProvider);
  final slots = <String, SpaceDto>{};
  bool disposed = false;
  ref.onDispose(() => disposed = true);
  int offset = 0;
  while (true) {
    final page = _data(await repo.listAdminSlots(offset: offset, limit: 100));
    if (disposed) {
      throw StateError('Request superseded');
    }
    for (final s in page.slots) {
      final bay = s.toSpaceDto();
      final id = bay.spaceCode;
      if (id.isEmpty || slots.containsKey(id)) {
        throw StateError('Incomplete slot table');
      }
      slots[id] = bay.copyWith(
          isStale: s.extra['is_stale'] == true ||
              (s.sensed && s.extra['camera_online'] == false),
          allocationStatus: s.extra['allocation_status']?.toString() ??
              (s.state == 'held' ? 'held' : bay.allocationStatus));
    }
    offset += page.slots.length;
    if (offset >= page.total) {
      break;
    }
    if (page.slots.isEmpty) {
      throw StateError('Incomplete slot table');
    }
  }
  return slots.values.toList();
});

typedef CampusGateEvent = ({String label, String direction, DateTime? time});

final campusGateEventsProvider =
    FutureProvider.autoDispose<List<CampusGateEvent>>((ref) async {
  final events = <CampusGateEvent>[];
  if (ref.watch(appConfigProvider).isMock) {
    final attempts =
        ref.watch(sentryScenarioProvider.select((s) => s.attemptHistory));
    for (final a in attempts) {
      events.add((
        label: a.plateText ?? 'Vehicle',
        direction: a.direction,
        time: a.startedAtUtc
      ));
    }
  } else {
    ref.watch(_liveUpdates);
    final repo = ref.watch(adminMonitoringRepositoryProvider);
    final payload = _data(await repo.listHistory(limit: 24));
    final rows = payload['events'] ??
        payload['items'] ??
        payload['history'] ??
        payload['attempts'];
    if (rows is! List) {
      throw StateError('Gate history unavailable');
    }
    for (final row in rows.whereType<Map<String, dynamic>>()) {
      final a = AdminHistoryAttemptDto.fromJson(row);
      events.add((
        label: a.plate ?? a.vehicleType ?? 'Vehicle',
        direction: row['direction']?.toString() ?? '',
        time: a.occurredAtUtc
      ));
    }
  }
  events.sort((a, b) => (b.time?.millisecondsSinceEpoch ?? 0)
      .compareTo(a.time?.millisecondsSinceEpoch ?? 0));
  return events.take(24).toList();
});

typedef CampusReviews = ({
  int total,
  List<({String title, String reason})> rows
});
final campusReviewsProvider =
    FutureProvider.autoDispose<CampusReviews>((ref) async {
  if (ref.watch(appConfigProvider).isMock) {
    final items = ref
        .watch(sentryScenarioProvider.select((s) => s.reviewQueue))
        .where((r) => !r.isResolved);
    return (
      total: items.length,
      rows: [
        for (final r in items)
          (title: r.plateText ?? 'Vehicle review', reason: r.reasonMessage)
      ]
    );
  }
  ref.watch(_liveUpdates);
  final repo = ref.watch(adminMonitoringRepositoryProvider);
  final page = _data(await repo.listPendingReviews(limit: 50));
  return (
    total: page.total,
    rows: [
      for (final r in page.reviews)
        (
          title: (r['plate'] ?? r['plate_text'] ?? 'Vehicle review').toString(),
          reason: (r['reason_message'] ??
                  r['reason'] ??
                  r['case_type'] ??
                  'Awaiting guard review')
              .toString(),
        )
    ]
  );
});

List<LotSummaryDto> campusLotSummaries(List<SpaceDto> bays) => [
      for (final meta in kCampusParkingLots)
        LotSummaryDto.fromSpaces(
            lotCode: meta.lotCode,
            lotName: meta.resolveName(bays),
            nearestLandmark: meta.nearestLandmark,
            spaces: bays,
            isOverflow: meta.isOverflow,
            isSchematicPending: meta.isSchematicPending),
    ];
