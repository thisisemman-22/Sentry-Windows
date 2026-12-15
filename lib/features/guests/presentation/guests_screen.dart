import 'live_guests.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/motion/motion.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/plate_badge.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/auth_models.dart';
import '../../../shared/models/spec_2026_models.dart';

/// Admin-only `Guests` workspace:
/// - Sub-tab 0: Visit Requests (`pending` | `approved` | `rejected` | `cancelled` | `expired`)
///   Approve or Reject (mandatory reason). Never reveals `BSUAL-XXXX` guest pass codes!
/// - Sub-tab 1: Guest Accounts (`Reset Password`, `Suspend` / `Reactivate`).
/// - Sub-tab 2: Overdue Guest Cars & History.
class GuestsScreen extends ConsumerStatefulWidget {
  const GuestsScreen({super.key});

  @override
  ConsumerState<GuestsScreen> createState() => _GuestsScreenState();
}

class _GuestsScreenState extends ConsumerState<GuestsScreen> {
  static const int _pageSize = 25;
  String _statusFilter = 'all';
  String _searchQuery = '';
  int _visitPage = 0;
  int _accountPage = 0;
  String? _feedback;
  bool _feedbackIsError = false;

  Widget _buildPaginationFooter(
    SentryPalette p, {
    required int total,
    required int page,
    required ValueChanged<int> onPageChanged,
  }) {
    final totalPages = total == 0 ? 1 : (total + _pageSize - 1) ~/ _pageSize;
    final safePage = page.clamp(0, totalPages - 1);
    final start = total == 0 ? 0 : safePage * _pageSize + 1;
    final end = total == 0 ? 0 : ((safePage + 1) * _pageSize).clamp(0, total);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            '$start–$end of $total · Page ${safePage + 1} of $totalPages',
            style: SentryTheme.mono(fontSize: 12, color: p.muted),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Previous page',
            onPressed: safePage == 0 ? null : () => onPageChanged(safePage - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: 'Next page',
            onPressed: (safePage + 1) >= totalPages
                ? null
                : () => onPageChanged(safePage + 1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(authControllerProvider).profile;
    final isAdmin = profile?.role.isAdmin ?? false;
    if (!isAdmin || profile == null) {
      return const ScreenScaffold(
        children: [
          PageIntro(
            title: 'Guests',
            subtitle: 'Campus guest visit approvals and guest accounts.',
          ),
          SizedBox(height: 18),
          RoleRestrictedPanel(
            featureName: 'Guest Visit Approvals & Accounts',
            minimumRole: 'administrator',
          ),
        ],
      );
    }

    final ops = ref.watch(desktopOpsControllerProvider);
    final subTab = ref.watch(guestsSubTabProvider).clamp(0, 2);
    const titles = [
      'Visit requests',
      'Guest accounts',
      'Overdue & history',
    ];
    const subtitles = [
      'Review incoming guest passes and approve or reject with a reason.',
      'Manage registered guest portal accounts and password resets.',
      'Inspect overdue guest vehicles and completed campus stays.',
    ];

    return ScreenScaffold(
      children: [
        PageIntro(
          title: titles[subTab],
          subtitle: subtitles[subTab],
        ),
        if (_feedback != null) ...[
          const SizedBox(height: 14),
          Callout(
            tone: _feedbackIsError ? PillTone.err : PillTone.ok,
            icon: _feedbackIsError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            title: _feedbackIsError ? 'Action blocked' : 'Updated',
            message: _feedback!,
          ),
        ],
        const SizedBox(height: 18),
        SmoothSwitcher(
          switchKey: subTab,
          child: ref.watch(appConfigProvider).isReal
              ? LiveGuests(key: ValueKey(subTab), tab: subTab)
              : switch (subTab) {
                  0 => _buildVisitRequestsTab(
                      context, ops.guestVisitRequests, profile),
                  1 =>
                    _buildGuestAccountsTab(context, ops.guestAccounts, profile),
                  _ =>
                    _buildOverdueAndHistoryTab(context, ops.guestVisitRequests),
                },
        ),
      ],
    );
  }

  Widget _buildVisitRequestsTab(
    BuildContext context,
    List<GuestVisitRequestDto> requests,
    ProfileDto actor,
  ) {
    final p = SentryPalette.of(context);
    final q = _searchQuery.trim().toLowerCase();
    final filtered = requests.where((r) {
      if (_statusFilter != 'all' && r.status != _statusFilter) {
        return false;
      }
      if (q.isEmpty) {
        return true;
      }
      return r.guestFullName.toLowerCase().contains(q) ||
          r.guestEmail.toLowerCase().contains(q) ||
          r.hostName.toLowerCase().contains(q) ||
          r.plateNumber.toLowerCase().contains(q) ||
          r.purpose.toLowerCase().contains(q);
    }).toList();

    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 780;
              final searchField = SizedBox(
                width: wide ? 300 : double.infinity,
                child: TextField(
                  key: const Key('guest_requests_search_field'),
                  decoration: const InputDecoration(
                    labelText: 'Search guest, host, or plate',
                    prefixIcon: Icon(Icons.search_rounded),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() {
                    _searchQuery = v;
                    _visitPage = 0;
                  }),
                ),
              );
              final chips = Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final status in const [
                    'all',
                    'pending',
                    'approved',
                    'rejected',
                    'cancelled',
                    'expired',
                  ])
                    FilterChip(
                      key: Key('guest_filter_$status'),
                      label: Text(status == 'all' ? 'All' : status),
                      selected: _statusFilter == status,
                      onSelected: (_) => setState(() {
                        _statusFilter = status;
                        _visitPage = 0;
                      }),
                    ),
                ],
              );
              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    searchField,
                    const SizedBox(height: 12),
                    Align(alignment: Alignment.centerRight, child: chips),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  searchField,
                  const SizedBox(width: 16),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: chips,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          if (filtered.isEmpty)
            const EmptyState(
              icon: Icons.event_busy_outlined,
              title: 'No matching guest requests',
              message:
                  'Live campus visit requests will appear here once submitted.',
            )
          else
            Builder(builder: (context) {
              final total = filtered.length;
              final totalPages =
                  total == 0 ? 1 : (total + _pageSize - 1) ~/ _pageSize;
              final safePage = _visitPage.clamp(0, totalPages - 1);
              final pageRows =
                  filtered.skip(safePage * _pageSize).take(_pageSize).toList();
              final plateWidth = PlateBadge.measureUniformWidth(
                context,
                pageRows.map((r) => (plateText: r.plateNumber, rfidUid: null)),
                isCompact: true,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < pageRows.length; i++) ...[
                    if (i > 0) Divider(color: p.line, height: 22),
                    _buildRequestRow(
                      context,
                      p,
                      pageRows[i],
                      actor,
                      plateWidth: plateWidth > 0 ? plateWidth : null,
                    ),
                  ],
                  _buildPaginationFooter(
                    p,
                    total: total,
                    page: safePage,
                    onPageChanged: (next) => setState(() => _visitPage = next),
                  ),
                ],
              );
            }),
        ],
      ),
    );
  }

  Widget _buildRequestRow(
    BuildContext context,
    SentryPalette p,
    GuestVisitRequestDto req,
    ProfileDto actor, {
    double? plateWidth,
  }) {
    final tone = switch (req.status) {
      'approved' => PillTone.ok,
      'pending' => PillTone.warn,
      'rejected' => PillTone.err,
      _ => PillTone.neutral,
    };

    final timeWindow =
        '${ManilaTime.formatDateTime(req.windowStartUtc)} – ${ManilaTime.formatTimeOnly(req.windowEndUtc)}';

    return SentryRowTile(
      leading: PlateBadge(
        plateText: req.plateNumber,
        isCompact: true,
        fixedWidth: plateWidth,
      ),
      title: req.guestFullName,
      subtitle: timeWindow,
      badges: [
        StatusPill(
          label: StatusPill.humanize(req.status),
          tone: tone,
        ),
        if (req.isOverdue())
          const StatusPill(
            label: 'Overdue inside campus',
            tone: PillTone.err,
          ),
      ],
      actions: [
        if (req.status == 'pending') ...[
          FilledButton(
            key: Key('approve_guest_req_${req.visitRequestId}'),
            onPressed: () async {
              final res = await ref
                  .read(desktopOpsControllerProvider.notifier)
                  .reviewGuestVisitRequest(
                    visitRequestId: req.visitRequestId,
                    approve: true,
                    actor: actor,
                  );
              if (!mounted) {
                return;
              }
              setState(() {
                _feedbackIsError = !res.ok;
                _feedback = res.ok
                    ? 'Approved visit for ${req.guestFullName}. Pass code remains private to guest mobile app.'
                    : (res.error?.message ?? 'Approval failed.');
              });
            },
            child: const Text('Approve'),
          ),
          OutlinedButton(
            key: Key('reject_guest_req_${req.visitRequestId}'),
            style: OutlinedButton.styleFrom(
              foregroundColor: SentryColors.crimson,
            ),
            onPressed: () => _openRejectDialog(context, req, actor),
            child: const Text('Reject'),
          ),
        ],
      ],
      onTap: () => showDetailsSheet<void>(
        context,
        frosted: true,
        title: req.guestFullName,
        subtitle: '${req.plateNumber} · ${req.status}',
        builder: (ctx) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KeyValueRow(label: 'Email', value: req.guestEmail),
            KeyValueRow(
                label: 'Host',
                value: '${req.hostName} (${req.hostDepartment})'),
            KeyValueRow(label: 'Purpose', value: req.purpose),
            KeyValueRow(label: 'Window', value: timeWindow, mono: true),
            KeyValueRow(
              label: 'Inside campus',
              value: req.isCurrentlyInside ? 'Yes' : 'No',
            ),
            if (req.rejectionReason != null)
              KeyValueRow(
                  label: 'Rejection reason', value: req.rejectionReason!),
            const Divider(height: 22),
            KeyValueRow(
                label: 'Request ID', value: req.visitRequestId, mono: true),
            KeyValueRow(
                label: 'Guest Account ID',
                value: req.guestAccountId,
                mono: true),
          ],
        ),
      ),
    );
  }

  Future<void> _openRejectDialog(
    BuildContext context,
    GuestVisitRequestDto req,
    ProfileDto actor,
  ) async {
    final reasonCtrl = TextEditingController();
    final confirmedReason = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final canSubmit = reasonCtrl.text.trim().isNotEmpty;
          return AlertDialog(
            title: Text('Reject guest visit — ${req.guestFullName}'),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'A clear rejection reason is mandatory before declining a guest visit request.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('guest_reject_reason_field'),
                    controller: reasonCtrl,
                    minLines: 2,
                    maxLines: 4,
                    onChanged: (_) => setModalState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Rejection reason *',
                      hintText: 'e.g. Outside approved host visiting hours',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const Key('guest_confirm_reject_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: SentryColors.crimson,
                  foregroundColor: Colors.white,
                ),
                onPressed: canSubmit
                    ? () => Navigator.of(ctx).pop(reasonCtrl.text.trim())
                    : null,
                child: const Text('Confirm Reject'),
              ),
            ],
          );
        },
      ),
    );
    if (confirmedReason == null || confirmedReason.isEmpty || !mounted) {
      return;
    }
    final res = await ref
        .read(desktopOpsControllerProvider.notifier)
        .reviewGuestVisitRequest(
          visitRequestId: req.visitRequestId,
          approve: false,
          rejectionReason: confirmedReason,
          actor: actor,
        );
    if (!mounted) {
      return;
    }
    setState(() {
      _feedbackIsError = !res.ok;
      _feedback = res.ok
          ? 'Rejected visit for ${req.guestFullName}: $confirmedReason'
          : (res.error?.message ?? 'Rejection failed.');
    });
  }

  Widget _buildGuestAccountsTab(
    BuildContext context,
    List<GuestAccountDto> accounts,
    ProfileDto actor,
  ) {
    final p = SentryPalette.of(context);
    return SentryCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Guest portal accounts',
            subtitle:
                'Reset forgotten passwords back to the General Password or suspend abusive guest accounts.',
          ),
          const SizedBox(height: 14),
          if (accounts.isEmpty)
            const EmptyState(
              icon: Icons.person_off_outlined,
              title: 'No guest accounts loaded',
              message: 'Guest accounts will appear here when synced.',
            )
          else
            Builder(builder: (context) {
              final total = accounts.length;
              final totalPages =
                  total == 0 ? 1 : (total + _pageSize - 1) ~/ _pageSize;
              final safePage = _accountPage.clamp(0, totalPages - 1);
              final pageAccounts =
                  accounts.skip(safePage * _pageSize).take(_pageSize).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < pageAccounts.length; i++) ...[
                    if (i > 0) Divider(color: p.line, height: 1),
                    SentryRowTile(
                      leading: MonogramAvatar(name: pageAccounts[i].fullName),
                      title: pageAccounts[i].fullName,
                      subtitle:
                          '${pageAccounts[i].email} · ${pageAccounts[i].phone}',
                      badges: [
                        StatusPill(
                          label: StatusPill.humanize(pageAccounts[i].status),
                          tone: pageAccounts[i].status == 'active'
                              ? PillTone.ok
                              : pageAccounts[i].status == 'suspended'
                                  ? PillTone.err
                                  : PillTone.warn,
                        ),
                      ],
                      actions: [
                        OutlinedButton(
                          key: Key(
                              'reset_guest_pwd_${pageAccounts[i].guestAccountId}'),
                          onPressed: () {
                            ref
                                .read(desktopOpsControllerProvider.notifier)
                                .resetGuestAccountPassword(
                                  guestAccountId: pageAccounts[i].guestAccountId,
                                  actor: actor,
                                );
                            setState(() {
                              _feedbackIsError = false;
                              _feedback =
                                  'Reset ${pageAccounts[i].fullName} to the General Password (first-login change required).';
                            });
                          },
                          child: const Text('Reset Password'),
                        ),
                        OutlinedButton(
                          key: Key(
                              'toggle_guest_suspend_${pageAccounts[i].guestAccountId}'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor:
                                pageAccounts[i].status == 'suspended'
                                    ? p.okText
                                    : SentryColors.crimson,
                          ),
                          onPressed: () {
                            final suspend =
                                pageAccounts[i].status != 'suspended';
                            ref
                                .read(desktopOpsControllerProvider.notifier)
                                .toggleGuestAccountSuspend(
                                  guestAccountId: pageAccounts[i].guestAccountId,
                                  suspend: suspend,
                                  actor: actor,
                                );
                            setState(() {
                              _feedbackIsError = false;
                              _feedback = suspend
                                  ? 'Suspended guest account ${pageAccounts[i].fullName}.'
                                  : 'Reactivated guest account ${pageAccounts[i].fullName}.';
                            });
                          },
                          child: Text(
                            pageAccounts[i].status == 'suspended'
                                ? 'Reactivate'
                                : 'Suspend',
                          ),
                        ),
                      ],
                    ),
                  ],
                  _buildPaginationFooter(
                    p,
                    total: total,
                    page: safePage,
                    onPageChanged: (next) =>
                        setState(() => _accountPage = next),
                  ),
                ],
              );
            }),
        ],
      ),
    );
  }

  Widget _buildOverdueAndHistoryTab(
    BuildContext context,
    List<GuestVisitRequestDto> requests,
  ) {
    final p = SentryPalette.of(context);
    final overdue = requests.where((r) => r.isOverdue()).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SentryCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: 'Overdue guest vehicles (${overdue.length})',
                subtitle:
                    'Guest cars currently inside campus past their approved window.',
              ),
              const SizedBox(height: 12),
              if (overdue.isEmpty)
                const EmptyState(
                  icon: Icons.verified_outlined,
                  title: 'No overdue guest vehicles',
                  message: 'All active campus guests are within window.',
                )
              else
                for (var i = 0; i < overdue.length; i++) ...[
                  if (i > 0) Divider(color: p.line, height: 18),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          PlateBadge(plateText: overdue[i].plateNumber),
                          Text(
                            '${overdue[i].guestFullName} · Host: ${overdue[i].hostName}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ],
                      ),
                      StatusPill(
                        label:
                            'Window ended ${ManilaTime.formatDateTime(overdue[i].windowEndUtc)}',
                        tone: PillTone.err,
                        monospace: true,
                      ),
                    ],
                  ),
                ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        SentryCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader(
                title: 'Guest visit log',
                subtitle:
                    'Historical record of approved, rejected, cancelled, and expired visits.',
              ),
              const SizedBox(height: 12),
              for (final r in requests)
                KeyValueRow(
                  label: '${r.guestFullName} (${r.plateNumber})',
                  value:
                      '${r.status} · ${ManilaTime.formatDateTime(r.windowStartUtc)}',
                  mono: true,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
