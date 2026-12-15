import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/widgets/plate_badge.dart';
import '../../../core/widgets/ui/record_inspector.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/contract_1_1_0_models.dart';

enum OperationsFeed { lots, cameras, events, overdue, cases, history }

final _historyDeniedOnlyProvider =
    StateProvider.autoDispose<bool>((ref) => false);

typedef _Row = Map<String, dynamic>;
T _require<T>(ApiEnvelope<T> result) {
  if (!result.ok || result.data == null) {
    throw StateError(result.error?.message ?? 'Service unavailable');
  }
  return result.data as T;
}

final _feed = FutureProvider.autoDispose
    .family<List<_Row>, OperationsFeed>((ref, section) async {
  final role = ref.watch(authControllerProvider.select((s) => s.profile?.role));
  if (role == null || !(role.isGuard || role.isAdmin)) {
    throw StateError('Sign in required');
  }
  ref.watch(campusOverviewRevisionProvider);
  final timer = Timer(const Duration(seconds: 45), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  final repo = ref.watch(guardOpsRepositoryProvider);
  switch (section) {
    case OperationsFeed.history:
      final deniedOnly = ref.watch(_historyDeniedOnlyProvider);
      if (deniedOnly) {
        return _require(await ref
                .watch(adminMonitoringRepositoryProvider)
                .listDeniedHistory(limit: 50))
            .events
            .map((e) => e.extra)
            .toList();
      }
      return (_require(await ref
              .watch(adminMonitoringRepositoryProvider)
              .listHistory(limit: 50))['events'] as List)
          .cast<_Row>();
    case OperationsFeed.lots:
      return (_require(await repo.getMonitorLots())['lots'] as List)
          .cast<_Row>();
    case OperationsFeed.cameras:
      return _require(await repo.getMonitorCameras()).cameras;
    case OperationsFeed.events:
      return _require(await repo.getMonitorEvents()).events;
    case OperationsFeed.overdue:
      return _require(await repo.getTodayGuestVisits(overdue: true))
          .where((g) => g.overdue && g.vehicleType == 'car')
          .map((g) => g.extra)
          .toList();
    case OperationsFeed.cases:
      final cases = <_Row>[];
      while (true) {
        final page =
            _require(await repo.listCases(limit: 100, offset: cases.length));
        cases.addAll(page.cases);
        if (cases.length >= page.total) {
          return cases;
        }
        if (page.cases.isEmpty) {
          throw StateError('Incomplete review queue');
        }
      }
  }
});

String _label(Object? value, {String fallback = 'Unknown'}) =>
    StatusPill.humanize(value?.toString(), fallback: fallback);

class LiveOperations extends ConsumerWidget {
  final String title;
  final List<OperationsFeed> sections;
  const LiveOperations(
      {super.key, required this.title, required this.sections});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = SentryPalette.of(context);
    return ScreenScaffold(
      children: [
        PageIntro(
          title: title,
          subtitle: 'Alangilan campus',
          actions: [
            OutlinedButton.icon(
              onPressed: () {
                for (final section in sections) {
                  ref.invalidate(_feed(section));
                }
              },
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Refresh'),
            ),
          ],
        ),
        for (final section in sections) ...[
          const SizedBox(height: 18),
          SentryCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHeader(
                  title: switch (section) {
                    OperationsFeed.history => 'Latest 50 gate records',
                    OperationsFeed.lots => 'Lot availability',
                    OperationsFeed.cameras => 'Cameras',
                    OperationsFeed.events => 'Recent events',
                    OperationsFeed.overdue => 'Overdue guest cars',
                    OperationsFeed.cases => 'Review cases',
                  },
                  trailing: section == OperationsFeed.history
                      ? FilterChip(
                          label: const Text('Denied only'),
                          selected: ref.watch(_historyDeniedOnlyProvider),
                          onSelected: (v) => ref
                              .read(_historyDeniedOnlyProvider.notifier)
                              .state = v,
                        )
                      : null,
                ),
                const SizedBox(height: 12),
                Divider(color: p.line, height: 1),
                const SizedBox(height: 12),
                ref.watch(_feed(section)).when(
                      loading: () => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 14),
                        child: LinearProgressIndicator(),
                      ),
                      error: (_, __) => Callout(
                        tone: PillTone.warn,
                        icon: Icons.cloud_off_outlined,
                        title: 'Feed unavailable',
                        message: 'Could not load live telemetry from backend.',
                        action: OutlinedButton(
                          onPressed: () => ref.invalidate(_feed(section)),
                          child: const Text('Retry'),
                        ),
                      ),
                      data: (items) {
                        if (items.isEmpty) {
                          return EmptyState(
                            icon: switch (section) {
                              OperationsFeed.lots =>
                                Icons.local_parking_outlined,
                              OperationsFeed.cameras => Icons.videocam_outlined,
                              OperationsFeed.cases => Icons.fact_check_outlined,
                              OperationsFeed.overdue =>
                                Icons.directions_car_outlined,
                              _ => Icons.sensors_rounded,
                            },
                            title: 'No records',
                            message: 'Live updates appear automatically.',
                          );
                        }
                        final plateWidth = PlateBadge.measureUniformWidth(
                          context,
                          items
                              .map((row) => _extractPlate(section, row))
                              .where((p) => p != null && p.trim().isNotEmpty)
                              .map((p) => (plateText: p, rfidUid: null)),
                          isCompact: true,
                        );
                        final fixedW = plateWidth > 0 ? plateWidth : null;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < items.length; i++) ...[
                              if (i > 0) Divider(color: p.line, height: 1),
                              _record(
                                context,
                                ref,
                                section,
                                items[i],
                                plateWidth: fixedW,
                              ),
                            ],
                          ],
                        );
                      },
                    ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String? _extractPlate(OperationsFeed section, _Row row) {
    return switch (section) {
      OperationsFeed.history => row['plate']?.toString(),
      OperationsFeed.overdue =>
        row['vehicle'] is Map ? row['vehicle']['plate']?.toString() : null,
      _ => row['plate']?.toString(),
    };
  }

  Widget _record(
    BuildContext context,
    WidgetRef ref,
    OperationsFeed section,
    _Row row, {
    double? plateWidth,
  }) {
    final summary = row['summary'];
    final plateRaw = _extractPlate(section, row);
    final (name, detail, pillLabel, pillTone) = switch (section) {
      OperationsFeed.history => (
          row['plate'] ?? row['vehicle_type'] ?? 'Vehicle',
          [
            _label(row['direction']),
            if (DateTime.tryParse(row['occurred_at']?.toString() ?? '')
                case final time?)
              ManilaTime.formatShort(time),
          ].join(' · '),
          _label(row['result']),
          _label(row['result']).contains('allow')
              ? PillTone.ok
              : _label(row['result']).contains('deny')
                  ? PillTone.err
                  : PillTone.neutral,
        ),
      OperationsFeed.lots => (
          (row['lot_code']?.toString().trim().isNotEmpty == true)
              ? row['lot_code']
              : 'Parking lot',
          row['overflow'] == true
              ? 'Overflow capacity'
              : '${row['available'] ?? '—'} available',
          row['overflow'] == true
              ? 'Overflow'
              : '${row['available'] ?? '—'} free',
          row['overflow'] == true ? PillTone.warn : PillTone.ok,
        ),
      OperationsFeed.cameras => (
          (row['producer_id']?.toString().trim().isNotEmpty == true)
              ? row['producer_id']
              : 'Camera',
          row['location']?.toString() ?? 'Gate feed',
          row['online'] == true ? 'Online' : 'Offline',
          row['online'] == true ? PillTone.ok : PillTone.err,
        ),
      OperationsFeed.events => (
          _label(row['event_type'], fallback: 'Gate event'),
          [
            if (DateTime.tryParse(row['occurred_at']?.toString() ?? '')
                case final time?)
              ManilaTime.formatShort(time),
          ].join(' · '),
          summary is Map &&
                  summary['outcome']?.toString().trim().isNotEmpty == true
              ? _label(summary['outcome'], fallback: 'Event')
              : 'Event',
          summary is Map &&
                  summary['outcome'].toString().toLowerCase().contains('allow')
              ? PillTone.ok
              : summary is Map &&
                      summary['outcome']
                          .toString()
                          .toLowerCase()
                          .contains('deny')
                  ? PillTone.err
                  : PillTone.info,
        ),
      OperationsFeed.overdue => (
          (row['guest_name']?.toString().trim().isNotEmpty == true)
              ? row['guest_name']
              : 'Guest visitor',
          row['vehicle'] is Map ? row['vehicle']['plate'] : 'Overdue vehicle',
          'Overdue',
          PillTone.err,
        ),
      OperationsFeed.cases => (
          _label(row['reason'], fallback: 'Review case'),
          row['lot_code'] != null
              ? 'Lot ${row['lot_code']}'
              : 'Manual verification',
          _label(row['status'], fallback: 'Pending'),
          _label(row['status']).toLowerCase() == 'resolved'
              ? PillTone.ok
              : _label(row['status']).toLowerCase() == 'claimed'
                  ? PillTone.info
                  : PillTone.warn,
        ),
    };
    return SentryRowTile(
      leading: plateRaw != null && plateRaw.trim().isNotEmpty
          ? PlateBadge(
              plateText: plateRaw,
              isCompact: true,
              fixedWidth: plateWidth,
            )
          : null,
      title: name?.toString() ?? 'Unknown',
      subtitle: detail?.toString().isNotEmpty == true ? detail.toString() : null,
      badges: [
        StatusPill(label: pillLabel, tone: pillTone),
      ],
      onTap: section == OperationsFeed.cases
          ? () => showDetailsSheet<void>(
                context,
                title: 'Review case',
                builder: (_) =>
                    _CaseDetail(type: row['case_type'], id: row['case_id']),
              )
          : section == OperationsFeed.history &&
                  row['attempt_id']?.toString().isNotEmpty == true
              ? () => showRecordInspector<AdminHistoryAttemptDto>(
                    context,
                    title: 'Gate attempt detail',
                    load: () => ref
                        .read(adminMonitoringRepositoryProvider)
                        .getHistoryAttempt(row['attempt_id'].toString()),
                    content: (ctx, attempt) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        KeyValueRow(
                          label: 'Attempt ID',
                          value: attempt.attemptId,
                          mono: true,
                        ),
                        KeyValueRow(
                          label: 'Direction',
                          value: _label(attempt.direction),
                        ),
                        if (attempt.plate != null)
                          KeyValueRow(label: 'Plate', value: attempt.plate!),
                        if (attempt.vehicleType != null)
                          KeyValueRow(
                            label: 'Vehicle type',
                            value: attempt.vehicleType!,
                          ),
                        if (attempt.gateId != null)
                          KeyValueRow(label: 'Gate', value: attempt.gateId!),
                        if (attempt.occurredAtUtc != null)
                          KeyValueRow(
                            label: 'Time',
                            value: ManilaTime.formatDateTime(
                                attempt.occurredAtUtc!),
                          ),
                        if (attempt.extra['result'] != null)
                          KeyValueRow(
                            label: 'Result',
                            value: _label(attempt.extra['result']),
                          ),
                        if (attempt.extra['reason'] != null ||
                            attempt.extra['denial_reason'] != null)
                          KeyValueRow(
                            label: 'Reason',
                            value: (attempt.extra['reason'] ??
                                    attempt.extra['denial_reason'])
                                .toString(),
                          ),
                      ],
                    ),
                  )
              : null,
    );
  }
}

class _CaseDetail extends ConsumerStatefulWidget {
  final String type, id;
  const _CaseDetail({required this.type, required this.id});
  @override
  ConsumerState<_CaseDetail> createState() => _CaseDetailState();
}

class _CaseDetailState extends ConsumerState<_CaseDetail> {
  final note = TextEditingController();
  _Row? record;
  String? error, slotAction;
  bool busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = _require(await ref
          .read(guardOpsRepositoryProvider)
          .getCaseDetail(caseType: widget.type, caseId: widget.id));
      if (mounted) {
        setState(() {
          record = result;
          busy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          busy = false;
        });
      }
    }
  }

  Future<void> _act(String action) async {
    if (busy ||
        ref.read(authControllerProvider).profile?.role.isGuard != true) {
      return;
    }
    final repo = ref.read(guardOpsRepositoryProvider);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      switch (action) {
        case 'claim':
          _require(
              await repo.claimCase(caseType: widget.type, caseId: widget.id));
          break;
        case 'release':
          _require(
              await repo.releaseCase(caseType: widget.type, caseId: widget.id));
          break;
        default:
          _require(await repo.resolveCase(
              caseType: widget.type,
              caseId: widget.id,
              request: GuardCaseResolveRequest(
                  decision: action,
                  reason: note.text.trim(),
                  slotAction: slotAction)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString());
      }
    }
    if (!mounted) {
      return;
    }
    ref.invalidate(_feed(OperationsFeed.cases));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final item = record;
    final guard =
        ref.watch(authControllerProvider).profile?.role.isGuard == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (busy) const LinearProgressIndicator(),
        if (error != null) ...[
          const SizedBox(height: 10),
          Callout(
            tone: PillTone.err,
            icon: Icons.error_outline_rounded,
            title: 'Action failed',
            message: error!,
          ),
          const SizedBox(height: 10),
        ],
        if (item != null) ...[
          KeyValueRow(label: 'Reason', value: _label(item['reason'])),
          KeyValueRow(label: 'Status', value: _label(item['status'])),
          if (item['lot_code'] != null)
            KeyValueRow(label: 'Lot', value: item['lot_code'].toString()),
          if (item['attempt'] case final Map attempt)
            for (final key in ['direction', 'lane_id', 'plate', 'outcome'])
              if (attempt[key] != null)
                KeyValueRow(label: _label(key), value: attempt[key].toString()),
          if (guard && ['open', 'claimed'].contains(item['status'])) ...[
            const SizedBox(height: 14),
            if (item['claimed_by_you'] == true) ...[
              TextField(
                controller: note,
                maxLength: 500,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Decision reason (at least 10 characters)',
                ),
              ),
              if (widget.type == 'slot') ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: slotAction,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Slot action'),
                  items: const [
                    DropdownMenuItem(
                      value: 'keep',
                      child: Text('Keep current slot'),
                    ),
                    DropdownMenuItem(
                      value: 'release',
                      child: Text('Release slot'),
                    ),
                    DropdownMenuItem(
                      value: 'reassign',
                      child: Text('Reassign slot'),
                    ),
                  ],
                  onChanged:
                      busy ? null : (v) => setState(() => slotAction = v),
                ),
              ],
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: busy ? null : () => _act('release'),
                      child: const Text('Release'),
                    ),
                    OutlinedButton(
                      onPressed: busy || note.text.trim().length < 10
                          ? null
                          : () => _act('deny'),
                      child: const Text('Deny'),
                    ),
                    FilledButton(
                      onPressed: busy || note.text.trim().length < 10
                          ? null
                          : () => _act('approve'),
                      child: const Text('Approve'),
                    ),
                  ],
                ),
              ),
            ] else
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: busy || item['claimed'] == true
                      ? null
                      : () => _act('claim'),
                  child: const Text('Claim case'),
                ),
              ),
          ],
        ],
      ],
    );
  }
}
