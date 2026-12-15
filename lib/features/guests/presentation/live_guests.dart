import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/plate_badge.dart';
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
    if (!result.ok || result.data == null) {
      throw StateError('Guest directory unavailable');
    }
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
  if (!result.ok || result.data == null) {
    throw StateError('Visit records unavailable');
  }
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
    if (!mounted) {
      return;
    }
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
              Future<void> runVisitAction(
                Future<ApiEnvelope<dynamic>> Function() call, {
                required String fallbackError,
                String? toastMessage,
              }) async {
                if (busy) {
                  return;
                }
                update(() {
                  busy = true;
                  error = null;
                });
                final result = await call();
                if (!ctx.mounted) {
                  return;
                }
                if (result.ok) {
                  ref.invalidate(_pages);
                  Navigator.pop(ctx);
                  if (toastMessage != null && mounted) {
                    showSentryToast(context, toastMessage, tone: PillTone.ok);
                  }
                } else {
                  update(() {
                    error = result.error?.message ?? fallbackError;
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
                        if (record.status == 'pending' ||
                            record.status == 'approved') ...[
                          const SizedBox(height: 12),
                          TextField(
                              decoration: InputDecoration(
                                  labelText: record.status == 'pending'
                                      ? 'Reason for rejection'
                                      : 'Reason for cancellation'),
                              onChanged: (val) => update(() => reason = val)),
                        ],
                        if (error != null) ...[
                          const SizedBox(height: 10),
                          Text(error!,
                              style: const TextStyle(color: SentryColors.crimson)),
                        ],
                      ])),
                  actions: [
                    TextButton(
                        onPressed: busy ? null : () => Navigator.pop(ctx),
                        child: const Text('Close')),
                    if (record.status == 'pending') ...[
                      OutlinedButton(
                          onPressed: busy || reason.trim().isEmpty
                              ? null
                              : () => runVisitAction(
                                    () => repo.rejectGuestVisit(
                                      visitId: v.visitId,
                                      reason: reason.trim(),
                                    ),
                                    fallbackError: 'Unable to review visit',
                                  ),
                          child: const Text('Reject')),
                      FilledButton(
                          onPressed: busy
                              ? null
                              : () => runVisitAction(
                                    () => repo.approveGuestVisit(v.visitId),
                                    fallbackError: 'Unable to review visit',
                                  ),
                          child: const Text('Approve'))
                    ],
                    if (record.status == 'approved') ...[
                      OutlinedButton(
                          onPressed: busy || reason.trim().isEmpty
                              ? null
                              : () => runVisitAction(
                                    () => repo.cancelGuestVisit(
                                      visitId: v.visitId,
                                      reason: reason.trim(),
                                    ),
                                    fallbackError: 'Unable to cancel visit',
                                    toastMessage: 'Visit cancelled',
                                  ),
                          child: const Text('Cancel visit')),
                      FilledButton.tonal(
                          onPressed: busy
                              ? null
                              : () => runVisitAction(
                                    () =>
                                        repo.regenerateGuestVisitCode(v.visitId),
                                    fallbackError:
                                        'Unable to regenerate pass code',
                                    toastMessage:
                                        'Pass code regenerated and sent to guest',
                                  ),
                          child: const Text('Regenerate pass code'))
                    ]
                  ]);
            }));
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final q = (
      tab: widget.tab,
      page: page,
      search: search,
      status: status,
      overdue: widget.tab == 2 && overdue
    );

    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: [
              'Visit requests',
              'Guest directory',
              'Visit history',
            ][widget.tab],
            subtitle: [
              'Approve or reject incoming campus guest passes.',
              'Manage guest portal access and password resets.',
              'Inspect overdue campus guest vehicles and completed stays.',
            ][widget.tab],
            trailing: widget.tab == 0
                ? SizedBox(
                    width: 170,
                    child: DropdownButtonFormField<String>(
                      initialValue: status,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Status',
                        isDense: true,
                      ),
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
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            status = v;
                            page = 0;
                          });
                        }
                      },
                    ),
                  )
                : widget.tab == 2
                    ? FilterChip(
                        label: const Text('Overdue only'),
                        selected: overdue,
                        onSelected: (v) => setState(() {
                          overdue = v;
                          page = 0;
                        }),
                      )
                    : null,
          ),
          const SizedBox(height: 16),
          Divider(color: p.line, height: 1),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: TextField(
                decoration: const InputDecoration(
                  labelText: 'Search guests',
                  prefixIcon: Icon(Icons.search_rounded, size: 19),
                  isDense: true,
                ),
                onChanged: (v) => setState(() {
                  page = 0;
                  search = v.trim();
                }),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ref.watch(_pages(q)).when(
                loading: () => const LinearProgressIndicator(),
                error: (_, __) => Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => ref.invalidate(_pages(q)),
                    child: const Text('Guest records unavailable · Retry'),
                  ),
                ),
                data: (d) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (d.total == 0)
                      const EmptyState(
                        icon: Icons.badge_outlined,
                        title: 'No matching records',
                        message:
                            'Matching guest accounts or visit passes appear here once synced.',
                      )
                    else ...[
                      for (var i = 0; i < d.users.length; i++) ...[
                        if (i > 0) Divider(color: p.line, height: 1),
                        SentryRowTile(
                          leading: MonogramAvatar(name: d.users[i].fullName),
                          title: d.users[i].fullName,
                          subtitle: d.users[i].email,
                          badges: [
                            StatusPill(
                              label: StatusPill.humanize(d.users[i].status),
                              tone: d.users[i].status == 'active'
                                  ? PillTone.ok
                                  : d.users[i].status == 'suspended'
                                      ? PillTone.err
                                      : PillTone.warn,
                            ),
                          ],
                          onTap: () => showDetailsSheet<void>(
                            context,
                            title: d.users[i].fullName,
                            builder: (_) => LiveAccount(
                              id: d.users[i].userId,
                              guest: true,
                              changed: () => ref.invalidate(_pages),
                            ),
                          ),
                        ),
                      ],
                      if (d.visits.isNotEmpty)
                        Builder(builder: (context) {
                          final plateWidth = PlateBadge.measureUniformWidth(
                            context,
                            d.visits.map(
                              (v) => (plateText: v.plate, rfidUid: null),
                            ),
                            isCompact: true,
                          );
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < d.visits.length; i++) ...[
                                if (i > 0) Divider(color: p.line, height: 1),
                                SentryRowTile(
                                  leading: PlateBadge(
                                    plateText: d.visits[i].plate,
                                    isCompact: true,
                                    fixedWidth:
                                        plateWidth > 0 ? plateWidth : null,
                                  ),
                                  title: d.visits[i].guestName,
                                  subtitle: [
                                    if (d.visits[i].visitDate != null)
                                      d.visits[i].visitDate!,
                                    if (d.visits[i].plate != null)
                                      d.visits[i].plate!,
                                  ].join(' · '),
                                  badges: [
                                    StatusPill(
                                      label:
                                          StatusPill.humanize(d.visits[i].status),
                                      tone: d.visits[i].status == 'approved'
                                          ? PillTone.ok
                                          : d.visits[i].status == 'rejected'
                                              ? PillTone.err
                                              : PillTone.warn,
                                    ),
                                  ],
                                  onTap: () => visit(d.visits[i]),
                                ),
                              ],
                            ],
                          );
                        }),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          '${d.total} records',
                          style:
                              SentryTheme.mono(fontSize: 12.5, color: p.muted),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Previous page',
                          onPressed:
                              page == 0 ? null : () => setState(() => page--),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        IconButton(
                          tooltip: 'Next page',
                          onPressed: (page + 1) * 25 >= d.total
                              ? null
                              : () => setState(() => page++),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
