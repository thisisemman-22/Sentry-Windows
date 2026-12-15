import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/providers.dart';
import '../../../core/motion/motion.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/plate_badge.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/fixtures/synthetic_fixtures.dart';
import '../../../shared/models/attempt_models.dart';
import '../../../shared/models/visit_models.dart';
import 'report_export_dialog.dart';

/// View 6: `Access Logs` — clean, searchable history of campus visits, gate
/// attempts, and registered drivers/vehicles.
class AccessLogsScreen extends ConsumerStatefulWidget {
  const AccessLogsScreen({super.key});

  @override
  ConsumerState<AccessLogsScreen> createState() => _AccessLogsScreenState();
}

class _AccessLogsScreenState extends ConsumerState<AccessLogsScreen> {
  int _activeSubTab = 0; // 0: Visits, 1: Attempts, 2: Drivers & vehicles
  String _visitStatusFilter = 'all'; // 'all' | 'active' | 'closed'
  String _searchQuery = '';
  String? _selectedUserCode;
  String? _selectedVehicleCodeFilter;

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      children: [
        PageIntro(
          title: 'Access logs',
          subtitle:
              'Search confirmed campus stays, gate attempts, and registered vehicles.',
          actions: [
            const ExportReportMenuButton(
              buttonKey: Key('access_logs_export_report_button'),
              defaultScope: ReportExportScope.campusVisits,
            ),
            SegmentTabs(
              keyPrefix: 'access_logs_subtab',
              labels: const [
                'Campus visits',
                'Gate attempts',
                'Drivers & vehicles',
              ],
              icons: const [
                Icons.directions_car_filled_outlined,
                Icons.history_rounded,
                Icons.badge_outlined,
              ],
              selected: _activeSubTab,
              onChanged: (i) => setState(() => _activeSubTab = i),
            ),
          ],
        ),
        const SizedBox(height: 24),

        SmoothSwitcher(
          switchKey: _activeSubTab,
          child: switch (_activeSubTab) {
            0 => _buildConfirmedVisitsTab(context),
            1 => _buildAttemptHistoryTab(context),
            _ => _buildParticipantMultiVehicleLookupTab(context),
          },
        ),
      ],
    );
  }

  ChoiceChip _buildFilterChip({
    Key? key,
    required BuildContext context,
    required String label,
    required bool selected,
    required ValueChanged<bool> onSelected,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final unselectedBg =
        isDark ? const Color(0xFF18181C) : const Color(0xFFF1F5F9);
    final unselectedBorder =
        isDark ? const Color(0xFF24242A) : const Color(0xFFE2E8F0);
    final unselectedText = isDark ? Colors.white : const Color(0xFF0F172A);

    return ChoiceChip(
      key: key,
      label: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : unselectedText,
        ),
      ),
      selected: selected,
      onSelected: onSelected,
      backgroundColor: unselectedBg,
      selectedColor: SentryColors.crimson,
      checkmarkColor: Colors.white,
      side: BorderSide(
        color: selected ? SentryColors.crimson : unselectedBorder,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    );
  }

  Widget _buildConfirmedVisitsTab(BuildContext context) {
    final p = SentryPalette.of(context);
    final sysState = ref.watch(sentryScenarioProvider);

    final filteredVisits = sysState.visits.where((v) {
      if (_visitStatusFilter == 'active' && !v.isActive) {
        return false;
      }
      if (_visitStatusFilter == 'closed' && v.isActive) {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toUpperCase();
        final vf = SentryFixtures.findVehicleByCode(v.vehicleCode);
        final pf = SentryFixtures.findParticipantByCode(v.userCode);
        final plate =
            vf?.plateDisplay(sysState.rosterMode)?.toUpperCase() ?? '';
        final name = pf?.displayName(sysState.rosterMode).toUpperCase() ?? '';
        if (!v.userCode.contains(q) &&
            !v.vehicleCode.contains(q) &&
            !v.visitCode.contains(q) &&
            !plate.contains(q) &&
            !name.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    return SentryCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 740;
              final searchBox = SizedBox(
                width: wide ? 340 : double.infinity,
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded, size: 19),
                    hintText: 'Search by driver, plate or vehicle code…',
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
              );
              final chips = Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildFilterChip(
                    context: context,
                    label: 'All',
                    selected: _visitStatusFilter == 'all',
                    onSelected: (_) =>
                        setState(() => _visitStatusFilter = 'all'),
                  ),
                  _buildFilterChip(
                    context: context,
                    label: 'Inside campus',
                    selected: _visitStatusFilter == 'active',
                    onSelected: (_) =>
                        setState(() => _visitStatusFilter = 'active'),
                  ),
                  _buildFilterChip(
                    context: context,
                    label: 'Exited',
                    selected: _visitStatusFilter == 'closed',
                    onSelected: (_) =>
                        setState(() => _visitStatusFilter = 'closed'),
                  ),
                ],
              );
              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    searchBox,
                    const SizedBox(height: 12),
                    Align(alignment: Alignment.centerRight, child: chips),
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
                      child: chips,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          if (filteredVisits.isEmpty)
            EmptyState(
              icon: Icons.search_off_rounded,
              title: sysState.visits.isEmpty
                  ? 'No campus visits recorded'
                  : 'No matching visits',
              message: sysState.visits.isEmpty
                  ? 'Confirmed gate passages will appear here once vehicles enter the campus.'
                  : 'Try clearing the filter or search query.',
              action: sysState.visits.isNotEmpty
                  ? OutlinedButton.icon(
                      onPressed: () => setState(() {
                        _visitStatusFilter = 'all';
                        _searchQuery = '';
                      }),
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                      label: const Text('Clear filters'),
                    )
                  : (ref.watch(appConfigProvider).isReal
                      ? OutlinedButton.icon(
                          key: const Key('access_logs_retry_button'),
                          onPressed: () {
                            ref
                                .read(sentryScenarioProvider.notifier)
                                .refreshRealSnapshot();
                          },
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Retry'),
                        )
                      : null),
            )
          else
            Builder(builder: (context) {
              final plateWidth = PlateBadge.measureUniformWidth(
                context,
                filteredVisits.map((visit) {
                  final vf = SentryFixtures.findVehicleByCode(visit.vehicleCode);
                  return (
                    plateText: vf?.plateDisplay(sysState.rosterMode),
                    rfidUid: vf?.rfidUid,
                  );
                }),
                isCompact: false,
              );
              final fixedW = plateWidth > 0 ? plateWidth : null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < filteredVisits.length; i++) ...[
                    if (i > 0) Divider(color: p.line, height: 22),
                    Builder(builder: (context) {
                      final visit = filteredVisits[i];
                      final pf =
                          SentryFixtures.findParticipantByCode(visit.userCode);
                      final vf =
                          SentryFixtures.findVehicleByCode(visit.vehicleCode);
                      return SentryRowTile(
                        leading: PlateBadge(
                          plateText: vf?.plateDisplay(sysState.rosterMode),
                          rfidUid: vf?.rfidUid,
                          fixedWidth: fixedW,
                        ),
                        title:
                            pf?.displayName(sysState.rosterMode) ?? visit.userCode,
                        subtitle:
                            'Bay ${visit.spaceCode ?? 'Unassigned'} · ${visit.isActive ? 'Entered ${ManilaTime.formatTimeOnly(visit.enteredAtUtc)}' : '${ManilaTime.formatTimeOnly(visit.enteredAtUtc)} – ${ManilaTime.formatTimeOnly(visit.exitedAtUtc)}'}',
                        badges: [
                          StatusPill(
                            label: visit.isActive ? 'Inside campus' : 'Exited',
                            tone: visit.isActive ? PillTone.ok : PillTone.neutral,
                          ),
                        ],
                        onTap: () => showDetailsSheet<void>(
                          context,
                          frosted: true,
                          title: pf?.displayName(sysState.rosterMode) ??
                              visit.userCode,
                          subtitle:
                              '${visit.visitCode} · Bay ${visit.spaceCode ?? 'N/A'}',
                          builder: (ctx) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              KeyValueRow(
                                  label: 'User code',
                                  value: visit.userCode,
                                  mono: true),
                              KeyValueRow(
                                  label: 'Vehicle code',
                                  value: visit.vehicleCode,
                                  mono: true),
                              KeyValueRow(
                                  label: 'Lot / Bay',
                                  value:
                                      '${visit.lotCode ?? '—'} · ${visit.spaceCode ?? '—'}',
                                  mono: true),
                              KeyValueRow(
                                  label: 'Entered',
                                  value: ManilaTime.formatDateTime(
                                      visit.enteredAtUtc),
                                  mono: true),
                              if (!visit.isActive)
                                KeyValueRow(
                                    label: 'Exited',
                                    value: ManilaTime.formatDateTime(
                                        visit.exitedAtUtc),
                                    mono: true),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ],
              );
            }),
        ],
      ),
    );
  }

  static String _plainGateName(AttemptDto att) =>
      att.direction == 'exit' || att.laneId.endsWith('-out')
          ? 'Exit Gate'
          : 'Entry Gate';

  static String _plainAttemptSummary(AttemptDto att) {
    final msg = att.latestDecision?.reasonMessage ?? '';
    final hasJargon = msg.contains('3-way') ||
        msg.contains('ArcFace') ||
        msg.contains('OCR') ||
        msg.contains('cosine') ||
        msg.contains('T13:');
    if (!hasJargon && msg.trim().isNotEmpty) {
      return msg;
    }
    final gate = _plainGateName(att);
    if (att.passageConfirmed || att.state == 'completed') {
      return '$gate · Verified crossing';
    }
    if (att.canConfirmPassage()) {
      return '$gate · Ready (${att.spaceCode ?? 'bay held'})';
    }
    if (att.state == 'guard_review_required') {
      return '$gate · Needs guard review';
    }
    if (att.state == 'authorization_denied') {
      return '$gate · Access denied';
    }
    if (att.state == 'expired') {
      return '$gate · Hold expired';
    }
    return '$gate · ${att.state.replaceAll('_', ' ')}';
  }

  Widget _buildAttemptHistoryTab(BuildContext context) {
    final p = SentryPalette.of(context);
    final sysState = ref.watch(sentryScenarioProvider);

    return SentryCard(
      padding: const EdgeInsets.all(26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Gate attempts',
            subtitle:
                'Every entry and exit check, including denied and expired holds.',
          ),
          const SizedBox(height: 18),
          if (sysState.attemptHistory.isEmpty)
            EmptyState(
              icon: Icons.history_toggle_off_rounded,
              title: 'No gate attempts recorded',
              message:
                  'Live entry and exit verification attempts will be logged here.',
              action: ref.watch(appConfigProvider).isReal
                  ? OutlinedButton.icon(
                      key: const Key('attempt_history_retry_button'),
                      onPressed: () {
                        ref
                            .read(sentryScenarioProvider.notifier)
                            .refreshRealSnapshot();
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Retry'),
                    )
                  : null,
            )
          else
            Builder(builder: (context) {
              final plateWidth = PlateBadge.measureUniformWidth(
                context,
                sysState.attemptHistory.map((att) => (
                      plateText: att.plateText,
                      rfidUid: att.rfidUid,
                    )),
                isCompact: true,
              );
              final fixedW = plateWidth > 0 ? plateWidth : null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < sysState.attemptHistory.length; i++) ...[
                    if (i > 0) Divider(color: p.line, height: 22),
                    Builder(builder: (context) {
                      final att = sysState.attemptHistory[i];
                      final outcome = att.latestDecision?.outcome ?? 'pending';
                      final pf =
                          SentryFixtures.findParticipantByCode(att.userCode);
                      return SentryRowTile(
                        leading: PlateBadge(
                          plateText: att.plateText,
                          rfidUid: att.rfidUid,
                          isCompact: true,
                          fixedWidth: fixedW,
                        ),
                        title: _plainAttemptSummary(att),
                        subtitle:
                            '${pf?.displayName(sysState.rosterMode) ?? att.userCode ?? 'Unregistered'} · ${_plainGateName(att)} · ${ManilaTime.formatTimeOnly(att.startedAtUtc)}',
                        badges: [
                          StatusPill.fromDecisionOutcome(outcome),
                        ],
                        onTap: () => showDetailsSheet<void>(
                          context,
                          frosted: true,
                          title: 'Gate attempt details',
                          subtitle: _plainGateName(att),
                          builder: (ctx) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              KeyValueRow(
                                label: 'Status',
                                value: att.state.replaceAll('_', ' '),
                              ),
                              KeyValueRow(
                                label: 'Gate',
                                value: _plainGateName(att),
                              ),
                              KeyValueRow(
                                label: 'Driver',
                                value: pf?.displayName(sysState.rosterMode) ??
                                    att.userCode ??
                                    'Unregistered',
                              ),
                              KeyValueRow(
                                label: 'Vehicle',
                                value: att.plateText ??
                                    att.rfidUid ??
                                    att.vehicleCode ??
                                    'Unknown',
                                mono: true,
                              ),
                              KeyValueRow(
                                label: 'Time',
                                value:
                                    ManilaTime.formatDateTime(att.startedAtUtc),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ],
              );
            }),
        ],
      ),
    );
  }

  Widget _buildParticipantMultiVehicleLookupTab(BuildContext context) {
    final p = SentryPalette.of(context);
    final sysState = ref.watch(sentryScenarioProvider);
    final isMock = ref.watch(appConfigProvider).isMock;

    if (sysState.participantDirectory.isEmpty) {
      return const SentryCard(
        child: EmptyState(
          icon: Icons.badge_outlined,
          title: 'No registered drivers loaded',
          message:
              'Participant directory records will appear here once synced.',
        ),
      );
    }

    final selectedUser = _selectedUserCode != null
        ? sysState.participantDirectory
            .where((u) => u.userCode == _selectedUserCode)
            .firstOrNull
        : (isMock
            ? (sysState.participantDirectory
                    .where((u) => u.userCode == 'U007')
                    .firstOrNull ??
                sysState.participantDirectory.firstOrNull)
            : null);

    final userVehicles = selectedUser?.vehicles ?? const [];

    final matchingVisits = selectedUser == null
        ? const <VisitDto>[]
        : sysState.visits.where((v) {
            if (v.userCode != selectedUser.userCode) return false;
            if (_selectedVehicleCodeFilter != null &&
                v.vehicleCode != _selectedVehicleCodeFilter) {
              return false;
            }
            return true;
          }).toList();

    final matchingAttempts = selectedUser == null
        ? const <AttemptDto>[]
        : sysState.attemptHistory.where((a) {
            if (a.userCode != selectedUser.userCode) return false;
            if (_selectedVehicleCodeFilter != null &&
                a.vehicleCode != _selectedVehicleCodeFilter) {
              return false;
            }
            return true;
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SentryCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(
                title: 'Select a registered driver',
                subtitle:
                    'Multi-vehicle owners keep separate history per vehicle.',
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: sysState.participantDirectory.map((u) {
                  final isSelected =
                      selectedUser != null && u.userCode == selectedUser.userCode;
                  return _buildFilterChip(
                    key: Key('lookup_user_${u.userCode}'),
                    context: context,
                    label: '${u.fullName} (${u.userCode})',
                    selected: isSelected,
                    onSelected: (_) {
                      setState(() {
                        _selectedUserCode = u.userCode;
                        _selectedVehicleCodeFilter = null;
                      });
                    },
                  );
                }).toList(),
              ),
              if (selectedUser != null) ...[
                const SizedBox(height: 22),
                Text(
                  'Vehicles registered to ${selectedUser.fullName}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _buildFilterChip(
                      key: const Key('filter_vehicle_all'),
                      context: context,
                      label: 'All vehicles (${userVehicles.length})',
                      selected: _selectedVehicleCodeFilter == null,
                      onSelected: (_) =>
                          setState(() => _selectedVehicleCodeFilter = null),
                    ),
                    ...userVehicles.map((vf) {
                      final isVehSelected =
                          _selectedVehicleCodeFilter == vf.vehicleCode;
                      return SentryCard(
                        key: Key('vehicle_card_${vf.vehicleCode}'),
                        selected: isVehSelected,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        radius: 14,
                        color: isVehSelected ? p.crimsonTint : p.subtle,
                        onTap: () {
                          setState(() {
                            _selectedVehicleCodeFilter = vf.vehicleCode;
                          });
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              vf.vehicleType == 'motorcycle'
                                  ? Icons.two_wheeler_rounded
                                  : Icons.directions_car_rounded,
                              size: 18,
                              color: isVehSelected ? p.crimson : p.slate,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              vf.vehicleCode,
                              style: SentryTheme.mono(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: p.text,
                              ),
                            ),
                            const SizedBox(width: 10),
                            PlateBadge(
                              plateText: vf.plateNumberDisplay,
                              rfidUid: vf.rfidUid,
                              isCompact: true,
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (selectedUser == null)
          const SentryCard(
            child: EmptyState(
              icon: Icons.person_search_outlined,
              title: 'No driver selected',
              message:
                  'Select a registered driver above to inspect their vehicles and visit history.',
            ),
          )
        else
          SentryCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHeader(
                  title: _selectedVehicleCodeFilter == null
                      ? 'History for ${selectedUser.fullName}'
                      : 'History for vehicle $_selectedVehicleCodeFilter',
                ),
              const SizedBox(height: 14),
              if (matchingVisits.isEmpty && matchingAttempts.isEmpty)
                const EmptyState(
                  icon: Icons.history_toggle_off_rounded,
                  title: 'No visits or attempts yet',
                  message:
                      'Records for this selection will appear here as vehicles pass the gate.',
                ),
              for (final v in matchingVisits)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      StatusPill(
                        label: v.isActive ? 'Inside campus' : 'Exited',
                        tone: v.isActive ? PillTone.ok : PillTone.neutral,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Vehicle ${v.vehicleCode} · Bay ${v.spaceCode} · Entered ${ManilaTime.formatShort(v.enteredAtUtc)}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              for (final a in matchingAttempts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      StatusPill.fromDecisionOutcome(
                        a.latestDecision?.outcome ?? 'denied',
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Vehicle ${a.vehicleCode ?? '—'} · ${_plainAttemptSummary(a)}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
