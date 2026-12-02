import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/contract_1_1_0_models.dart';

enum OperationsFeed { lots, cameras, events, overdue, cases, history }

typedef _Row = Map<String, dynamic>;
T _require<T>(ApiEnvelope<T> result) {
  if (!result.ok || result.data == null)
    throw StateError(result.error?.message ?? 'Service unavailable');
  return result.data as T;
}

final _feed = FutureProvider.autoDispose
    .family<List<_Row>, OperationsFeed>((ref, section) async {
  final role = ref.watch(authControllerProvider.select((s) => s.profile?.role));
  if (role == null || !(role.isGuard || role.isAdmin))
    throw StateError('Sign in required');
  ref.watch(campusOverviewRevisionProvider);
  final timer = Timer(const Duration(seconds: 45), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  final repo = ref.watch(guardOpsRepositoryProvider);
  switch (section) {
    case OperationsFeed.history:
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
        if (cases.length >= page.total) return cases;
        if (page.cases.isEmpty) throw StateError('Incomplete review queue');
      }
  }
});

String _label(Object? value) =>
    (value?.toString() ?? 'Unknown').replaceAll('_', ' ').toLowerCase();

class LiveOperations extends ConsumerWidget {
  final String title;
  final List<OperationsFeed> sections;
  const LiveOperations(
      {super.key, required this.title, required this.sections});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ScreenScaffold(children: [
      PageIntro(title: title, subtitle: 'Alangilan campus', actions: [
        IconButton(
            tooltip: 'Refresh',
            onPressed: () {
              for (final section in sections) {
                ref.invalidate(_feed(section));
              }
            },
            icon: const Icon(Icons.refresh))
      ]),
      for (final section in sections) ...[
        const SizedBox(height: 16),
        SectionHeader(
            title: switch (section) {
          OperationsFeed.history => 'Latest 50 gate records',
          OperationsFeed.lots => 'Lot availability',
          OperationsFeed.cameras => 'Cameras',
          OperationsFeed.events => 'Recent events',
          OperationsFeed.overdue => 'Overdue guest cars',
          OperationsFeed.cases => 'Review cases'
        }),
        ref.watch(_feed(section)).when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) => ListTile(
                title: const Text('Feed unavailable'),
                trailing: TextButton(
                    onPressed: () => ref.invalidate(_feed(section)),
                    child: const Text('Retry'))),
            data: (items) => items.isEmpty
                ? const ListTile(title: Text('No records'))
                : Column(children: [
                    for (final row in items)
                      _record(context, ref, section, row),
                  ])),
      ]
    ]);
  }

  Widget _record(
      BuildContext context, WidgetRef ref, OperationsFeed section, _Row row) {
    final summary = row['summary'];
    final (name, detail) = switch (section) {
      OperationsFeed.history => (
          row['plate'] ?? row['vehicle_type'] ?? 'Vehicle',
          [
            _label(row['direction']),
            _label(row['result']),
            if (DateTime.tryParse(row['occurred_at']?.toString() ?? '')
                case final time?)
              ManilaTime.formatShort(time)
          ].join(' · ')
        ),
      OperationsFeed.lots => (
          row['lot_code'],
          row['overflow'] == true
              ? 'Overflow'
              : "${row['available'] ?? '—'} available"
        ),
      OperationsFeed.cameras => (
          row['producer_id'],
          row['online'] == true ? 'Online' : 'Offline'
        ),
      OperationsFeed.events => (
          _label(row['event_type']),
          [
            if (summary is Map && summary['outcome'] != null)
              _label(summary['outcome']),
            if (DateTime.tryParse(row['occurred_at']?.toString() ?? '')
                case final time?)
              ManilaTime.formatShort(time)
          ].join(' · ')
        ),
      OperationsFeed.overdue => (
          row['guest_name'],
          row['vehicle'] is Map ? row['vehicle']['plate'] : null
        ),
      OperationsFeed.cases => (_label(row['reason']), _label(row['status'])),
    };
    return SentryRowTile(
        title: name?.toString() ?? 'Unknown',
        subtitle: detail?.toString(),
        onTap: section == OperationsFeed.cases
            ? () => showDetailsSheet<void>(context,
                title: 'Review case',
                builder: (_) =>
                    _CaseDetail(type: row['case_type'], id: row['case_id']))
            : null);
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
      if (mounted)
        setState(() {
          record = result;
          busy = false;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          busy = false;
        });
    }
  }

  Future<void> _act(String action) async {
    if (busy || ref.read(authControllerProvider).profile?.role.isGuard != true)
      return;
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
      if (mounted) setState(() => error = e.toString());
    }
    if (!mounted) return;
    ref.invalidate(_feed(OperationsFeed.cases));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final item = record;
    final guard =
        ref.watch(authControllerProvider).profile?.role.isGuard == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (busy) const LinearProgressIndicator(),
      if (error != null) Text(error!),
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
          if (item['claimed_by_you'] == true) ...[
            TextField(
                controller: note,
                maxLength: 500,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                    labelText: 'Decision reason (at least 10 characters)')),
            if (widget.type == 'slot')
              DropdownButton<String>(
                  hint: const Text('Slot action'),
                  value: slotAction,
                  items: [
                    for (final action in ['keep', 'release', 'reassign'])
                      DropdownMenuItem(value: action, child: Text(action))
                  ],
                  onChanged:
                      busy ? null : (v) => setState(() => slotAction = v)),
            Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
              for (final action in ['release', 'deny', 'approve'])
                TextButton(
                    onPressed: busy ||
                            (action != 'release' &&
                                note.text.trim().length < 10)
                        ? null
                        : () => _act(action),
                    child: Text(action))
            ])
          ] else
            Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                    onPressed: busy || item['claimed'] == true
                        ? null
                        : () => _act('claim'),
                    child: const Text('Claim case')))
        ]
      ]
    ]);
  }
}
