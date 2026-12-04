import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/ui/record_inspector.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/auth_models.dart';
import '../../../shared/models/contract_1_1_0_models.dart';
import '../../access_logs/presentation/access_logs_screen.dart';
import '../../device_monitoring/presentation/device_monitoring_screen.dart';
import '../../guard_ops/presentation/live_operations.dart';
import '../../guard_reviews/presentation/guard_reviews_screen.dart';
import '../../live_gate_monitoring/presentation/live_gate_monitoring_screen.dart';

final _liveGuardsProvider = FutureProvider.autoDispose
    .family<AdminUsersListDto, ({String q, String status, int page})>(
        (ref, filter) async {
  final res = await ref.watch(adminMonitoringRepositoryProvider).listGuards(
        q: filter.q.trim().isEmpty ? null : filter.q.trim(),
        status: filter.status == 'all' ? null : filter.status,
        limit: 25,
        offset: filter.page * 25,
      );
  if (!res.ok || res.data == null) {
    throw StateError(res.error?.message ?? 'Guard roster unavailable');
  }
  return res.data!;
});

/// Unified `Monitoring` workspace controlled via sidebar submenus:
/// - Sub-page 0: Live Gates
/// - Sub-page 1: Review Cases
/// - Sub-page 2: Entries & Exits (Access logs)
/// - Sub-page 3: Cameras & Devices (Site devices telemetry)
/// - Sub-page 4: Guard Accounts (Admin only — Guard roster CRUD)
class MonitoringScreen extends ConsumerWidget {
  const MonitoringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(authControllerProvider).profile;
    final isAdmin = profile?.role.isAdmin ?? false;
    final maxTab = isAdmin ? 4 : 3;
    final rawTab = ref.watch(monitoringSubTabProvider);
    final subTab = rawTab.clamp(0, maxTab);

    return SmoothSwitcher(
      switchKey: subTab,
      child: switch (subTab) {
        0 => const LiveGateMonitoringScreen(),
        1 => const GuardReviewsScreen(),
        2 => ref.watch(appConfigProvider).isReal
            ? const LiveOperations(
                title: 'Entries and exits',
                sections: [OperationsFeed.history])
            : const AccessLogsScreen(),
        3 => const DeviceMonitoringScreen(),
        _ => const _GuardAccountsAdminTab(),
      },
    );
  }
}

class _GuardAccountsAdminTab extends ConsumerStatefulWidget {
  const _GuardAccountsAdminTab();

  @override
  ConsumerState<_GuardAccountsAdminTab> createState() =>
      _GuardAccountsAdminTabState();
}

class _GuardAccountsAdminTabState
    extends ConsumerState<_GuardAccountsAdminTab> {
  static const int _pageSize = 25;
  String? _banner;
  bool _bannerIsError = false;
  String _guardSearch = '';
  String _guardStatusFilter = 'all';
  int _guardPage = 0;

  ProfileDto _toProfile(AdminUserDto u) {
    final active = u.status != 'inactive' &&
        u.status != 'deactivated' &&
        u.status != 'suspended';
    return ProfileDto(
      userId: u.userId,
      userCode: u.universityId,
      username: u.email ?? u.universityId,
      fullName: u.fullName,
      role: UserRole.guard,
      assignedStation: u.buildingId ?? (u.email ?? u.universityId),
      isActive: active,
      email: u.email,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final profile = ref.watch(authControllerProvider).profile;
    if (profile == null || !profile.role.isAdmin) {
      return const ScreenScaffold(
        children: [
          RoleRestrictedPanel(
            featureName: 'Security Guard Accounts',
            minimumRole: 'administrator',
          ),
        ],
      );
    }
    final isReal = ref.watch(appConfigProvider).isReal;
    final ops = ref.watch(desktopOpsControllerProvider);
    final filter = (
      q: _guardSearch,
      status: _guardStatusFilter,
      page: _guardPage,
    );
    final liveAsync = isReal ? ref.watch(_liveGuardsProvider(filter)) : null;

    final mockGuards = ops.guardAccounts.where((g) {
      if (_guardStatusFilter == 'active' && !g.isActive) {
        return false;
      }
      if (_guardStatusFilter == 'inactive' && g.isActive) {
        return false;
      }
      final q = _guardSearch.trim().toUpperCase();
      if (q.isNotEmpty &&
          !g.fullName.toUpperCase().contains(q) &&
          !g.userCode.toUpperCase().contains(q) &&
          !g.assignedStation.toUpperCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    final totalGuards =
        isReal ? (liveAsync?.valueOrNull?.total ?? 0) : mockGuards.length;
    final totalPages =
        totalGuards == 0 ? 1 : (totalGuards + _pageSize - 1) ~/ _pageSize;
    final safePage = _guardPage.clamp(0, totalPages - 1);
    final guardsList = isReal
        ? (liveAsync?.valueOrNull?.users.map(_toProfile).toList() ??
            <ProfileDto>[])
        : mockGuards.skip(safePage * _pageSize).take(_pageSize).toList();

    return ScreenScaffold(
      children: [
        PageIntro(
          title: 'Guard accounts',
          subtitle:
              'Administrator-only roster for security guard desktop logins and gate assignments.',
          actions: [
            if (isReal)
              OutlinedButton.icon(
                onPressed: () => ref.invalidate(_liveGuardsProvider(filter)),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Refresh'),
              ),
            FilledButton.icon(
              key: const Key('guard_add_btn'),
              onPressed: () => _openGuardDialog(context, actor: profile),
              icon: const Icon(Icons.person_add_outlined, size: 18),
              label: const Text('Add Guard'),
            ),
          ],
        ),
        if (_banner != null) ...[
          const SizedBox(height: 14),
          Callout(
            tone: _bannerIsError ? PillTone.err : PillTone.ok,
            icon: _bannerIsError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            title: _bannerIsError ? 'Guard Roster Error' : 'Guard Roster Updated',
            message: _banner!,
          ),
        ],
        const SizedBox(height: 18),
        SentryCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 680;
                  final searchBox = SizedBox(
                    width: wide ? 300 : double.infinity,
                    child: TextField(
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search_rounded, size: 19),
                        hintText: isReal
                            ? 'Search guard name or university ID…'
                            : 'Search guard name, ID, or station…',
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() {
                        _guardSearch = v;
                        _guardPage = 0;
                      }),
                    ),
                  );
                  final statusChips = Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final st in const ['all', 'active', 'inactive'])
                        ChoiceChip(
                          label: Text(
                            st == 'all'
                                ? 'All'
                                : st == 'active'
                                    ? 'Active'
                                    : 'Inactive',
                          ),
                          selected: _guardStatusFilter == st,
                          onSelected: (_) => setState(() {
                            _guardStatusFilter = st;
                            _guardPage = 0;
                          }),
                        ),
                    ],
                  );
                  if (!wide) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        searchBox,
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: statusChips,
                        ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      searchBox,
                      const SizedBox(width: 14),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: statusChips,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              if (liveAsync?.isLoading == true && liveAsync?.valueOrNull == null)
                const LinearProgressIndicator()
              else if (liveAsync?.hasError == true)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () =>
                        ref.invalidate(_liveGuardsProvider(filter)),
                    child: const Text('Guard roster unavailable · Retry'),
                  ),
                )
              else if (guardsList.isEmpty)
                const EmptyState(
                  icon: Icons.security_outlined,
                  title: 'No guard accounts loaded',
                  message: 'Guard accounts will populate here once synced.',
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < guardsList.length; i++) ...[
                      if (i > 0) Divider(color: p.line, height: 1),
                      _buildGuardRow(
                        context,
                        p,
                        guardsList[i],
                        profile,
                        filter,
                      ),
                    ],
                    if (totalGuards > 0) ...[
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            '${safePage * _pageSize + 1}–${((safePage + 1) * _pageSize).clamp(0, totalGuards)} of $totalGuards · Page ${safePage + 1} of $totalPages',
                            style: SentryTheme.mono(
                                fontSize: 12, color: p.muted),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Previous page',
                            onPressed: safePage == 0
                                ? null
                                : () =>
                                    setState(() => _guardPage = safePage - 1),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          IconButton(
                            tooltip: 'Next page',
                            onPressed: (safePage + 1) >= totalPages
                                ? null
                                : () =>
                                    setState(() => _guardPage = safePage + 1),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGuardRow(
    BuildContext context,
    SentryPalette p,
    ProfileDto guard,
    ProfileDto actor,
    ({String q, String status, int page}) filter,
  ) {
    final isReal = ref.watch(appConfigProvider).isReal;
    return SentryRowTile(
      leading: MonogramAvatar(name: guard.fullName),
      title: guard.fullName,
      subtitle: guard.assignedStation,
      onTap: isReal
          ? () {
              final repo = ref.read(adminMonitoringRepositoryProvider);
              showDetailsSheet<void>(
                context,
                title: guard.fullName,
                subtitle: guard.assignedStation,
                builder: (ctx) => Column(
                  children: [
                    for (final decision in [false, true])
                      SentryRowTile(
                        title: decision ? 'Decision log' : 'Guard activity',
                        onTap: () => showRecordInspector(
                          ctx,
                          title: decision ? 'Decision log' : 'Guard activity',
                          load: () => decision
                              ? repo.getGuardDecisionLog(guard.userId)
                              : repo.getGuardActivity(guard.userId),
                          content: (ctx, data) {
                            final rows = data['items'] ??
                                data[decision ? 'decisions' : 'activity'];
                            if (rows is! List) {
                              return const Text('No records available.');
                            }
                            return recordList(
                              rows.whereType<Map>().map(
                                    (r) => SentryRowTile(
                                      title: (r['action'] ??
                                              r['decision'] ??
                                              r['event_type'] ??
                                              'Gate event')
                                          .toString(),
                                      subtitle:
                                          (r['reason'] ?? r['station'])
                                              ?.toString(),
                                    ),
                                  ),
                              empty: 'No records available.',
                            );
                          },
                        ),
                      ),
                  ],
                ),
              );
            }
          : null,
      badges: [
        StatusPill(
          label: guard.userCode,
          tone: PillTone.neutral,
          monospace: true,
        ),
        StatusPill(
          label: guard.isActive ? 'active' : 'inactive',
          tone: guard.isActive ? PillTone.ok : PillTone.err,
        ),
      ],
      actions: [
        OutlinedButton(
          key: Key('guard_edit_${guard.userCode}'),
          onPressed: () =>
              _openGuardDialog(context, actor: actor, existing: guard),
          child: const Text('Edit'),
        ),
        if (guard.isActive)
          OutlinedButton(
            key: Key('guard_suspend_${guard.userCode}'),
            onPressed: () async {
              var reasonText = '';
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => StatefulBuilder(
                  builder: (ctx, update) => AlertDialog(
                    title: Text('Suspend ${guard.fullName}'),
                    content: SizedBox(
                      width: 380,
                      child: TextField(
                        autofocus: true,
                        decoration: const InputDecoration(
                          labelText: 'Suspension reason',
                        ),
                        onChanged: (v) => update(() => reasonText = v),
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: reasonText.trim().isEmpty
                            ? null
                            : () => Navigator.pop(ctx, true),
                        child: const Text('Suspend'),
                      ),
                    ],
                  ),
                ),
              );
              if (confirmed != true ||
                  reasonText.trim().isEmpty ||
                  !mounted) {
                return;
              }
              if (isReal) {
                final repo = ref.read(adminMonitoringRepositoryProvider);
                final res = await repo.suspendGuard(
                  userId: guard.userId,
                  reason: reasonText.trim(),
                );
                if (!mounted) {
                  return;
                }
                if (res.ok) {
                  ref.invalidate(_liveGuardsProvider(filter));
                  setState(() {
                    _bannerIsError = false;
                    _banner =
                        'Suspended guard ${guard.fullName} (${guard.userCode}).';
                  });
                } else {
                  setState(() {
                    _bannerIsError = true;
                    _banner =
                        res.error?.message ?? 'Unable to suspend guard.';
                  });
                }
                return;
              }
              ref
                  .read(desktopOpsControllerProvider.notifier)
                  .toggleGuardActive(guard.userId, actor: actor);
              setState(() {
                _bannerIsError = false;
                _banner =
                    'Suspended guard ${guard.fullName} (${guard.userCode}).';
              });
            },
            child: const Text('Suspend'),
          ),
        OutlinedButton(
          key: Key('guard_toggle_${guard.userCode}'),
          style: OutlinedButton.styleFrom(
            foregroundColor: guard.isActive ? SentryColors.crimson : p.okText,
          ),
          onPressed: () async {
            if (isReal) {
              final repo = ref.read(adminMonitoringRepositoryProvider);
              final res = guard.isActive
                  ? await repo.deactivateGuard(
                      userId: guard.userId,
                      reason: 'Administrator deactivated guard account.',
                    )
                  : await repo.activateGuard(guard.userId);
              if (!mounted) {
                return;
              }
              if (res.ok) {
                ref.invalidate(_liveGuardsProvider(filter));
                setState(() {
                  _bannerIsError = false;
                  _banner =
                      '${guard.isActive ? 'Deactivated' : 'Activated'} guard ${guard.fullName} (${guard.userCode}).';
                });
              } else {
                setState(() {
                  _bannerIsError = true;
                  _banner =
                      res.error?.message ?? 'Unable to update guard status.';
                });
              }
              return;
            }
            ref
                .read(desktopOpsControllerProvider.notifier)
                .toggleGuardActive(guard.userId, actor: actor);
            setState(() {
              _bannerIsError = false;
              _banner =
                  '${guard.isActive ? 'Deactivated' : 'Activated'} guard ${guard.fullName} (${guard.userCode}).';
            });
          },
          child: Text(guard.isActive ? 'Deactivate' : 'Activate'),
        ),
      ],
    );
  }

  Future<void> _openGuardDialog(
    BuildContext context, {
    required ProfileDto actor,
    ProfileDto? existing,
  }) async {
    final codeCtrl = TextEditingController(text: existing?.userCode ?? '');
    final nameCtrl = TextEditingController(text: existing?.fullName ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final stationCtrl = TextEditingController(
      text: existing?.assignedStation ?? 'Main Gate Booth 1',
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Security Guard' : 'Edit Guard'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('guard_dialog_code_field'),
                controller: codeCtrl,
                decoration:
                    const InputDecoration(labelText: 'Guard Code (e.g. G002)'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('guard_dialog_name_field'),
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Full Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('guard_dialog_email_field'),
                controller: emailCtrl,
                decoration: const InputDecoration(labelText: 'Email / Login'),
              ),
              if (!ref.read(appConfigProvider).isReal) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const Key('guard_dialog_station_field'),
                  controller: stationCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Assigned Station'),
                ),
              ],
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('guard_dialog_save_btn'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true &&
        codeCtrl.text.trim().isNotEmpty &&
        nameCtrl.text.trim().isNotEmpty &&
        mounted) {
      final isReal = ref.read(appConfigProvider).isReal;
      if (isReal) {
        final email = emailCtrl.text.trim().isEmpty
            ? '${codeCtrl.text.trim().toLowerCase()}@sentry.batstateu.edu.ph'
            : emailCtrl.text.trim();
        final res = existing == null
            ? await ref.read(adminMonitoringRepositoryProvider).createGuard(
                  AdminCreateGuardRequest(
                    universityId: codeCtrl.text.trim().toUpperCase(),
                    email: email,
                    fullName: nameCtrl.text.trim(),
                  ),
                )
            : await ref.read(adminUsersRepositoryProvider).updateUser(
                  userId: existing.userId,
                  request: AdminUpdateUserRequest(
                    fullName: nameCtrl.text.trim(),
                    email: email,
                  ),
                );
        if (!mounted) {
          return;
        }
        if (res.ok) {
          ref.invalidate(_liveGuardsProvider((
            q: _guardSearch,
            status: _guardStatusFilter,
            page: _guardPage,
          )));
          setState(() {
            _bannerIsError = false;
            _banner =
                '${existing == null ? 'Added' : 'Updated'} guard ${nameCtrl.text.trim()} (${codeCtrl.text.trim().toUpperCase()}).';
          });
        } else {
          setState(() {
            _bannerIsError = true;
            _banner = res.error?.message ?? 'Unable to save guard account.';
          });
        }
        return;
      }
      ref.read(desktopOpsControllerProvider.notifier).addOrUpdateGuardAccount(
            existingUserId: existing?.userId,
            userCode: codeCtrl.text,
            fullName: nameCtrl.text,
            email: emailCtrl.text.trim().isEmpty
                ? '${codeCtrl.text.trim().toLowerCase()}@sentry.batstateu.edu.ph'
                : emailCtrl.text,
            assignedStation: stationCtrl.text,
            actor: actor,
          );
      setState(() {
        _bannerIsError = false;
        _banner =
            '${existing == null ? 'Added' : 'Updated'} guard ${nameCtrl.text.trim()} (${codeCtrl.text.trim().toUpperCase()}).';
      });
    }
  }
}
