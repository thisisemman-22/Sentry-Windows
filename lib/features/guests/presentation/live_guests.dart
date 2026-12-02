import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../users/presentation/live_account.dart';

typedef _Query = ({
  int tab,
  int page,
  String search,
  String status,
  bool overdue
});
typedef _Page = ({
  int total,
  List<AdminGuestVisitDto> visits,
  List<AdminUserDto> users
});
final _pages = FutureProvider.autoDispose.family<_Page, _Query>((ref, q) async {
  final repo = ref.watch(adminGuestsRepositoryProvider);
  final filter = q.status == 'All' ? null : q.status;
  if (q.tab == 1) {
    final result =
        await repo.listGuests(q: q.search, offset: q.page * 25, limit: 25);
    if (!result.ok || result.data == null)
      throw StateError('Guest directory unavailable');
    return (
      total: result.data!.total,
      users: result.data!.users,
      visits: <AdminGuestVisitDto>[]
    );
  }
  final result = await repo.listGuestVisits(
      q: q.search,
      offset: q.page * 25,
      limit: 25,
      status: filter,
      overdue: q.overdue ? true : null);
  if (!result.ok || result.data == null)
    throw StateError('Visit records unavailable');
  return (
    total: result.data!.total,
    users: <AdminUserDto>[],
    visits: result.data!.visits
  );
});

class LiveGuests extends ConsumerStatefulWidget {
  final int tab;
  const LiveGuests({super.key, required this.tab});
  @override
  ConsumerState<LiveGuests> createState() => _LiveGuestsState();
}

class _LiveGuestsState extends ConsumerState<LiveGuests> {
  String search = '', status = 'All';
  int page = 0;
  bool overdue = true;
  Future<void> visit(AdminGuestVisitDto v) async {
    final repo = ref.read(adminGuestsRepositoryProvider);
    final response = await repo.getGuestVisit(v.visitId);
    if (!mounted) return;
    final record = response.data;
    if (!response.ok || record == null) {
      showSentryToast(context, 'Visit details unavailable', tone: PillTone.err);
      return;
    }
    String reason = '';
    bool busy = false;
    String? error;
    await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
              Future<void> review(bool approve) async {
                if (busy) return;
                update(() => busy = true);
                final result = approve
                    ? await repo.approveGuestVisit(v.visitId)
                    : await repo.rejectGuestVisit(
                        visitId: v.visitId, reason: reason.trim());
                if (!ctx.mounted) return;
                if (result.ok) {
                  ref.invalidate(_pages);
                  Navigator.pop(ctx);
                } else {
                  update(() {
                    error = result.error?.message ?? 'Unable to review visit';
                    busy = false;
                  });
                }
              }

              return AlertDialog(
                  title: Text(record.guestName),
                  scrollable: true,
                  content: SizedBox(
                      width: 400,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        KeyValueRow(
                            label: 'Visit date',
                            value: record.visitDate ?? 'Unknown'),
                        KeyValueRow(
                            label: 'Host', value: record.host ?? 'Unknown'),
                        KeyValueRow(
                            label: 'Purpose',
                            value: record.purpose ?? 'Unknown'),
                        KeyValueRow(
                            label: 'Vehicle',
                            value: record.plate ??
                                record.vehicleType ??
                                'Unknown'),
                        KeyValueRow(label: 'Status', value: record.status),
                        if (record.status == 'pending')
                          TextField(
                              decoration: const InputDecoration(
                                  labelText: 'Reason for rejection'),
                              onChanged: (v) => update(() => reason = v)),
                        if (error != null) Text(error!)
                      ])),
                  actions: [
                    TextButton(
                        onPressed: busy ? null : () => Navigator.pop(ctx),
                        child: const Text('Close')),
                    if (record.status == 'pending') ...[
                      OutlinedButton(
                          onPressed: busy || reason.trim().isEmpty
                              ? null
                              : () => review(false),
                          child: const Text('Reject')),
                      FilledButton(
                          onPressed: busy ? null : () => review(true),
                          child: const Text('Approve'))
                    ]
                  ]);
            }));
  }

  @override
  Widget build(BuildContext context) {
    final q = (
      tab: widget.tab,
      page: page,
      search: search,
      status: status,
      overdue: widget.tab == 2 && overdue
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(
          title: [
            'Visit requests',
            'Guest directory',
            'Visit history'
          ][widget.tab],
          trailing: widget.tab == 0
              ? DropdownButton<String>(
                  value: status,
                  items: [
                    for (final s in [
                      'All',
                      'pending',
                      'approved',
                      'rejected',
                      'cancelled',
                      'expired'
                    ])
                      DropdownMenuItem(value: s, child: Text(s))
                  ],
                  onChanged: (v) => setState(() {
                        status = v!;
                        page = 0;
                      }))
              : widget.tab == 2
                  ? FilterChip(
                      label: const Text('Overdue only'),
                      selected: overdue,
                      onSelected: (v) => setState(() {
                            overdue = v;
                            page = 0;
                          }))
                  : null),
      TextField(
          decoration: const InputDecoration(
              labelText: 'Search guests', prefixIcon: Icon(Icons.search)),
          onChanged: (v) => setState(() {
                page = 0;
                search = v.trim();
              })),
      ref.watch(_pages(q)).when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => TextButton(
              onPressed: () => ref.invalidate(_pages(q)),
              child: const Text('Guest records unavailable · Retry')),
          data: (d) => Column(children: [
                for (final u in d.users)
                  SentryRowTile(
                      title: u.fullName,
                      subtitle: u.email,
                      badges: [Text(u.status ?? 'Unknown')],
                      onTap: () => showDetailsSheet<void>(context,
                          title: u.fullName,
                          builder: (_) => LiveAccount(
                              id: u.userId,
                              guest: true,
                              changed: () => ref.invalidate(_pages)))),
                for (final v in d.visits)
                  SentryRowTile(
                      title: v.guestName,
                      subtitle: [
                        if (v.visitDate != null) v.visitDate!,
                        if (v.plate != null) v.plate!
                      ].join(' · '),
                      badges: [Text(v.status)],
                      onTap: () => visit(v)),
                if (d.total == 0)
                  const ListTile(title: Text('No matching records')),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Text('${d.total} records'),
                  IconButton(
                      tooltip: 'Previous page',
                      onPressed:
                          page == 0 ? null : () => setState(() => page--),
                      icon: const Icon(Icons.chevron_left)),
                  IconButton(
                      tooltip: 'Next page',
                      onPressed: (page + 1) * 25 >= d.total
                          ? null
                          : () => setState(() => page++),
                      icon: const Icon(Icons.chevron_right))
                ])
              ]))
    ]);
  }
}
