import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/desktop_shell.dart';
import '../../../app/providers.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/plate_badge.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../shared/models/attempt_models.dart';
import '../../../shared/models/parking_models.dart';
import '../../../shared/models/spec_2026_models.dart';
import '../../access_logs/presentation/report_export_dialog.dart';
import 'campus_tactical_map.dart';
import 'overview_charts.dart';
import 'spatial_glass.dart';

/// Campus totals, lot availability, and operational activity for administrators.
class OverviewScreen extends ConsumerWidget {
  const OverviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = SentryPalette.of(context);
    final sysState = ref.watch(sentryScenarioProvider);
    final opsState = ref.watch(desktopOpsControllerProvider);
    final config = ref.watch(appConfigProvider);
    final isAdmin =
        ref.watch(authControllerProvider.select((s) => s.role.isAdmin));
    final kpis = sysState.computeDashboardKpis();
    final lotSummaries = sysState.computeLotSummaries();
    final hasLiveSnapshot = !config.isReal ||
        sysState.spaces.isNotEmpty ||
        sysState.visits.isNotEmpty ||
        sysState.devices.isNotEmpty;
    final awaitingLotTelemetry = config.isReal && sysState.spaces.isEmpty;
    final activeAttempt = _pickFocusAttempt(sysState.activeLaneAttempts.values);
    final metrics = [
      (
        'Confirmed inside',
        hasLiveSnapshot ? kpis.activeVisitsCount : null,
        DesktopNavTab.monitoring,
        2
      ),
      (
        'Available bays',
        !awaitingLotTelemetry ? kpis.trulyAvailableSpaces : null,
        DesktopNavTab.parking,
        0
      ),
      (
        'Active gate lanes',
        hasLiveSnapshot ? sysState.activeLaneAttempts.length : null,
        DesktopNavTab.monitoring,
        0
      ),
      (
        'Pending reviews',
        hasLiveSnapshot ? kpis.pendingGuardReviewsCount : null,
        DesktopNavTab.monitoring,
        1
      ),
    ];
    void openMonitoring(int tab) {
      ref.read(monitoringSubTabProvider.notifier).state = tab;
      ref.read(selectedDesktopTabProvider.notifier).state =
          DesktopNavTab.monitoring;
    }

    final map = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: ColoredBox(
        color: p.lotGround,
        child: SizedBox(
            height: 370,
            child: CampusTacticalMap(
              lotSummaries: lotSummaries,
              allSpaces: sysState.spaces,
              awaitingTelemetry: awaitingLotTelemetry,
              layerPillsTop: 12,
              playInsets: const EdgeInsets.fromLTRB(16, 62, 16, 20),
              onInspectLotDetails: (lot) => _showLotDetails(context, ref, lot),
              onOpenLotBlueprint: (lot) {
                ref.read(selectedParkingLotProvider.notifier).state = lot;
                ref.read(selectedDesktopTabProvider.notifier).state =
                    DesktopNavTab.parking;
              },
            )),
      ),
    );
    return ScreenScaffold(children: [
      PageIntro(title: 'Campus overview', actions: [
        IconButton(
            key: const Key('overview_floating_search_bar'),
            tooltip: 'Search workspace',
            icon: const Icon(Icons.search),
            onPressed: () => showCommandPalette(context, ref)),
        if (config.isReal)
          IconButton(
              key: const Key('overview_retry_button'),
              tooltip: 'Refresh dashboard',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref
                  .read(sentryScenarioProvider.notifier)
                  .refreshRealSnapshot()),
        const ExportReportMenuButton(
            buttonKey: Key('overview_export_report_button'),
            defaultScope: ReportExportScope.parkingUtilization),
      ]),
      if (config.isReal && sysState.lastRealApiError != null)
        const Callout(
            tone: PillTone.warn,
            icon: Icons.cloud_off_outlined,
            title: 'Connection interrupted',
            message: 'Refresh to reconnect to campus operations.'),
      const SizedBox(height: 20),
      LayoutBuilder(builder: (context, bounds) {
        final columns = bounds.maxWidth < 680 ? 2 : 4;
        return Material(
            color: p.card,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: p.line)),
            clipBehavior: Clip.antiAlias,
            child: Wrap(children: [
              for (final (label, value, target, tab) in metrics)
                SizedBox(
                    width: bounds.maxWidth / columns,
                    child: InkWell(
                      onTap: () {
                        if (target == DesktopNavTab.monitoring) {
                          openMonitoring(tab);
                        } else {
                          ref.read(selectedDesktopTabProvider.notifier).state =
                              target;
                        }
                      },
                      child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 14),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(label,
                                    style: TextStyle(
                                        color: p.slate,
                                        fontWeight: FontWeight.w600)),
                                const SizedBox(height: 4),
                                Text(value?.toString() ?? '—',
                                    style: SentryTheme.display(
                                            fontSize: 32,
                                            fontWeight: FontWeight.w700,
                                            color: p.text)
                                        .copyWith(fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ])),
                                if (value == null)
                                  Text('Awaiting backend connection',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                              ])),
                    )),
            ]));
      }),
      const SizedBox(height: 24),
      const SectionHeader(title: 'Campus capacity'),
      const SizedBox(height: 12),
      map,
      const SizedBox(height: 16),
      _DashboardPair(
        first: CampusMixDonutCard(
            lotSummaries: lotSummaries,
            spaces: sysState.spaces,
            hasLiveSnapshot:
                !awaitingLotTelemetry && sysState.spaces.isNotEmpty,
            onOpenParking: () => ref
                .read(selectedDesktopTabProvider.notifier)
                .state = DesktopNavTab.parking),
        second: GateActivityBarChartCard(
            visits: sysState.visits,
            attemptHistory: sysState.attemptHistory,
            hasLiveSnapshot: hasLiveSnapshot,
            onExpand: () => openMonitoring(2)),
      ),
      const SizedBox(height: 16),
      _DashboardPair(
        first: _ActiveGateEncounterCard(
            attempt: activeAttempt,
            hasLiveSnapshot: hasLiveSnapshot,
            onJumpToGate: (lane) {
              if (lane != null) {
                ref.read(focusedLaneProvider.notifier).state = lane;
              }
              openMonitoring(0);
            }),
        second: _SystemHealthGlassCard(
            health: opsState.systemHealth,
            onlineDevices: kpis.onlineDevicesCount,
            totalDevices: kpis.totalDevicesCount,
            hasLiveSnapshot: hasLiveSnapshot,
            canRetryDeadLetters: isAdmin,
            onRetryDeadLetter: (id) async {
              final actor = ref.read(authControllerProvider).profile;
              if (actor != null) {
                await ref
                    .read(desktopOpsControllerProvider.notifier)
                    .retryDeadLetter(id, actor: actor);
              }
            }),
      ),
      const SizedBox(height: 16),
      _RecentActivityGlassCard(
          events: sysState.recentActivityFeed,
          onlineDevices: kpis.onlineDevicesCount,
          totalDevices: kpis.totalDevicesCount,
          onViewAll: () => openMonitoring(2),
          onInspectDevices: () => openMonitoring(3)),
    ]);
  }

  static AttemptDto? _pickFocusAttempt(Iterable<AttemptDto> attempts) {
    if (attempts.isEmpty) return null;
    for (final a in attempts) {
      if (a.state == 'guard_review_required') return a;
    }
    for (final a in attempts) {
      if (a.state == 'authorization_allowed') return a;
    }
    return attempts.first;
  }

  static void _showLotDetails(
    BuildContext context,
    WidgetRef ref,
    LotSummaryDto lot,
  ) {
    showDetailsSheet<void>(
      context,
      frosted: true,
      title: 'Lot ${lot.lotCode} · ${lot.lotName}',
      subtitle: 'Near ${lot.nearestLandmark} · ${lot.totalSpaces} bays total',
      builder: (ctx) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (lot.conflictCount > 0) ...[
              Callout(
                tone: PillTone.err,
                icon: Icons.report_problem_outlined,
                title: '${lot.conflictCount} occupancy conflict detected',
                message: 'Camera occupancy disagrees with backend assignment. '
                    'Check the Parking map to resolve.',
              ),
              const SizedBox(height: 16),
            ],
            const SectionHeader(
              title: 'Overhead camera reading',
              subtitle: 'What the lot camera physically sees right now.',
            ),
            const SizedBox(height: 10),
            KeyValueRow(
              label: 'Empty bays',
              value: '${lot.physicalAvailable}',
              mono: true,
              trailing: const StatusPill(label: 'Empty', tone: PillTone.ok),
            ),
            KeyValueRow(
              label: 'Occupied bays',
              value: '${lot.physicalOccupied}',
              mono: true,
              trailing:
                  const StatusPill(label: 'Occupied', tone: PillTone.crimson),
            ),
            KeyValueRow(
              label: 'Unknown / stale',
              value: '${lot.physicalUnknownOrStale}',
              mono: true,
              trailing:
                  const StatusPill(label: 'Unknown', tone: PillTone.neutral),
            ),
            const SizedBox(height: 20),
            const SectionHeader(
              title: 'Backend reservation state',
              subtitle: 'Holds and confirmed visits managed by FastAPI.',
            ),
            const SizedBox(height: 10),
            KeyValueRow(
              label: 'Open (unassigned)',
              value: '${lot.allocationUnassigned}',
              mono: true,
              trailing: const StatusPill(label: 'Open', tone: PillTone.ok),
            ),
            KeyValueRow(
              label: 'Held at gate (30s)',
              value: '${lot.allocationHeld}',
              mono: true,
              trailing: const StatusPill(label: 'Held', tone: PillTone.warn),
            ),
            KeyValueRow(
              label: 'Assigned to visit',
              value: '${lot.allocationAssigned}',
              mono: true,
              trailing:
                  const StatusPill(label: 'Assigned', tone: PillTone.crimson),
            ),
          ],
        );
      },
      actionsBuilder: (ctx) => [
        FilledButton.icon(
          onPressed: () {
            Navigator.of(ctx).maybePop();
            ref.read(selectedParkingLotProvider.notifier).state = lot.lotCode;
            ref.read(selectedDesktopTabProvider.notifier).state =
                DesktopNavTab.parking;
          },
          icon: const Icon(Icons.map_outlined, size: 18),
          label: const Text('Open in Parking map'),
        ),
      ],
    );
  }
}

class _DashboardPair extends StatelessWidget {
  final Widget first;
  final Widget second;
  const _DashboardPair({required this.first, required this.second});
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, bounds) {
        if (bounds.maxWidth < 780) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [first, const SizedBox(height: 16), second]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: first),
          const SizedBox(width: 16),
          Expanded(child: second)
        ]);
      });
}

class _ActiveGateEncounterCard extends StatelessWidget {
  final AttemptDto? attempt;
  final bool hasLiveSnapshot;
  final ValueChanged<String?> onJumpToGate;

  const _ActiveGateEncounterCard({
    required this.attempt,
    required this.hasLiveSnapshot,
    required this.onJumpToGate,
  });

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final a = attempt;

    if (a == null) {
      return SpatialGlass(
        radius: 24,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: p.subtle,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.videocam_outlined, color: p.muted, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Active gate lane', style: panelTitleStyle(p, size: 16)),
                  Text(
                    hasLiveSnapshot
                        ? 'No active gate encounters'
                        : 'Awaiting live gate feed',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            GlassIconButton(
              icon: Icons.north_east_rounded,
              tooltip: 'Inspect gate lanes',
              onPressed: () => onJumpToGate(null),
              size: 34,
            ),
          ],
        ),
      );
    }

    return SentryCard(
      semanticLabel: 'Inspect active gate lane',
      onTap: () => onJumpToGate(a.laneId),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionHeader(
            title: 'Gate encounter',
            trailing: Icon(Icons.arrow_outward, size: 18, color: p.muted)),
        const SizedBox(height: 12),
        PlateBadge(plateText: a.plateText, rfidUid: a.rfidUid, isCompact: true),
        const SizedBox(height: 8),
        Text(
            '${_humanLaneName(a.laneId)} · Verification stage ${a.currentStageNumber.clamp(1, 6)} of 6'),
      ]),
    );
  }

  static String _humanLaneName(String laneId) {
    switch (laneId) {
      case 'lane-car-in':
        return 'North Car Entry';
      case 'lane-car-out':
        return 'North Car Exit';
      case 'lane-moto-in':
        return 'Motorcycle Entry';
      case 'lane-moto-out':
        return 'Motorcycle Exit';
      default:
        return laneId;
    }
  }
}

// ---------------------------------------------------------------------------
// Card C — Recent Gate Activity (Vinora "Recent Messages" clean 2-line list)
// ---------------------------------------------------------------------------

class _RecentActivityGlassCard extends StatelessWidget {
  final List<String> events;
  final int onlineDevices;
  final int totalDevices;
  final VoidCallback onViewAll;
  final VoidCallback onInspectDevices;

  const _RecentActivityGlassCard({
    required this.events,
    required this.onlineDevices,
    required this.totalDevices,
    required this.onViewAll,
    required this.onInspectDevices,
  });

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final devicesHealthy = totalDevices > 0 && onlineDevices == totalDevices;

    return SpatialGlass(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Recent gate activity',
                  style: panelTitleStyle(p, size: 17),
                ),
              ),
              if (totalDevices > 0)
                GestureDetector(
                  onTap: onInspectDevices,
                  child: SoftChip(
                    '$onlineDevices/$totalDevices online',
                    tone: devicesHealthy ? SoftChipTone.ok : SoftChipTone.warn,
                  ),
                ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: onViewAll,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 32),
                ),
                child: const Text('View all'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (events.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: EmptyState(
                icon: Icons.history_toggle_off_rounded,
                title: 'No recent gate activity',
                message:
                    'Live gate passage and review events will appear here.',
              ),
            )
          else
            for (var i = 0; i < events.take(3).length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _ReadableActivityTile(raw: events[i], palette: p),
            ],
        ],
      ),
    );
  }
}

class _ReadableActivityTile extends StatelessWidget {
  final String raw;
  final SentryPalette palette;
  const _ReadableActivityTile({required this.raw, required this.palette});

  @override
  Widget build(BuildContext context) {
    final parsed = _humanizeActivity(raw);
    final (Color bg, Color fg, IconData icon) = switch (parsed.tone) {
      SoftChipTone.ok => (palette.okTint, palette.ok, Icons.check_rounded),
      SoftChipTone.warn => (
          palette.warnTint,
          palette.warnText,
          Icons.visibility_outlined
        ),
      SoftChipTone.crimson => (
          palette.errTint,
          palette.errText,
          Icons.warning_amber_rounded
        ),
      SoftChipTone.neutral => (
          palette.subtle,
          palette.slate,
          Icons.sensors_rounded
        ),
    };

    return GlassTile(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            child: Icon(icon, size: 17, color: fg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  parsed.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: SentryTheme.sansFontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: palette.text,
                  ),
                ),
                Text(
                  parsed.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: SentryTheme.sansFontFamily,
                    fontSize: 12,
                    color: palette.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            'PHT',
            style: SentryTheme.mono(fontSize: 10.5, color: palette.muted),
          ),
        ],
      ),
    );
  }

  static ({String title, String subtitle, SoftChipTone tone}) _humanizeActivity(
      String msg) {
    final upper = msg.toUpperCase();
    final parts = msg.split(':');
    final source = parts.length > 1 ? parts.first.trim() : 'Gate event';
    final detail = parts.length > 1 ? parts.sublist(1).join(':').trim() : msg;

    final tone = (upper.contains('DENIED') ||
            upper.contains('CONFLICT') ||
            upper.contains('EXPIRED'))
        ? SoftChipTone.crimson
        : (upper.contains('CONFIRMED') || upper.contains('ALLOWED'))
            ? SoftChipTone.ok
            : SoftChipTone.warn;

    String cleanSource = source
        .replaceAll('GATE-NORTH/CAR-IN', 'North Car Entry')
        .replaceAll('GATE-NORTH/MOTO-IN', 'Motorcycle Entry')
        .replaceAll('GATE-NORTH/CAR-OUT', 'North Car Exit')
        .replaceAll('LOT B1 OVERHEAD CAM', 'Lot B1 Camera');

    return (
      title: detail,
      subtitle: cleanSource,
      tone: tone,
    );
  }
}

// ---------------------------------------------------------------------------
// Card D — System Health & Failed Deliveries (Dead Letters)
// ---------------------------------------------------------------------------

class _SystemHealthGlassCard extends StatelessWidget {
  final SystemHealthDto health;
  final int onlineDevices;
  final int totalDevices;
  final bool hasLiveSnapshot;
  final bool canRetryDeadLetters;
  final Future<void> Function(String id) onRetryDeadLetter;

  const _SystemHealthGlassCard({
    required this.health,
    required this.onlineDevices,
    required this.totalDevices,
    required this.hasLiveSnapshot,
    required this.canRetryDeadLetters,
    required this.onRetryDeadLetter,
  });

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final failedLetters =
        health.deadLetters.where((d) => d.status == 'failed').toList();
    final isHealthy =
        health.overallStatus == 'healthy' && failedLetters.isEmpty;
    final hasHealth = hasLiveSnapshot && health.overallStatus != 'unknown';

    return SpatialGlass(
      key: const Key('dashboard_system_health_card'),
      radius: 22,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'System health',
                  style: panelTitleStyle(p, size: 16.5),
                ),
              ),
              SoftChip(
                !hasHealth
                    ? 'Awaiting telemetry'
                    : (isHealthy ? 'Healthy' : 'Degraded'),
                tone: !hasHealth
                    ? SoftChipTone.neutral
                    : (isHealthy ? SoftChipTone.ok : SoftChipTone.warn),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            !hasHealth
                ? 'Scheduler & cameras awaiting connection'
                : 'Scheduler ${health.schedulerStatus == 'running' ? 'running' : 'degraded'} · $onlineDevices/$totalDevices cameras online',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: p.muted,
                  fontSize: 12.5,
                ),
          ),
          if (failedLetters.isNotEmpty) ...[
            const SizedBox(height: 12),
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('inspect_failed_deliveries'),
                  icon: const Icon(Icons.outbox_outlined),
                  label: Text('Failed deliveries (${failedLetters.length})'),
                  onPressed: () => showDetailsSheet<void>(context,
                      title: 'Failed deliveries',
                      builder: (ctx) => Consumer(builder: (ctx, ref, _) {
                            final failures = ref
                                .watch(desktopOpsControllerProvider)
                                .systemHealth
                                .deadLetters
                                .where((d) => d.status == 'failed');
                            if (failures.isEmpty) {
                              return const Text(
                                  'All deliveries have been retried.');
                            }
                            return Column(children: [
                              for (final d in failures)
                                SentryRowTile(
                                    title: d.recipient,
                                    subtitle: d.errorMessage,
                                    actions: [
                                      if (canRetryDeadLetters)
                                        OutlinedButton(
                                            key: Key(
                                                'dead_letter_retry_${d.id}'),
                                            onPressed: () =>
                                                onRetryDeadLetter(d.id),
                                            child: const Text('Retry')),
                                    ])
                            ]);
                          })),
                )),
          ],
        ],
      ),
    );
  }
}
