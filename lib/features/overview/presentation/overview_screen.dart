import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../app/providers.dart';
import '../../../core/motion/motion.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../state/campus_feeds.dart';
import '../../../shared/models/parking_models.dart';
import '../../parking_management/presentation/lot_blueprint_canvas.dart';
import 'campus_aerial_painter.dart';
import 'campus_tactical_map.dart';
import 'overview_charts.dart';

enum _Lens { parking, activity, reviews, health }

class OverviewScreen extends ConsumerWidget {
  const OverviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = SentryPalette.of(context);
    final parking = ref.watch(campusBaysProvider);
    final gates = ref.watch(campusGateEventsProvider);
    final queue = ref.watch(campusReviewsProvider);
    final mock = ref.watch(appConfigProvider).isMock;
    final lots = campusLotSummaries(parking.valueOrNull ?? []);
    final health =
        ref.watch(desktopOpsControllerProvider.select((s) => s.systemHealth));
    final parkingReady = parking.valueOrNull != null;
    final failures =
        health.deadLetters.where((d) => d.status == 'failed').length;
    final reviews = queue.valueOrNull?.total;
    final latest = gates.valueOrNull?.firstOrNull;
    final degraded = parking.hasError || gates.hasError || queue.hasError;
    void inspect(_Lens lens, {String? lot, Offset? anchor}) {
      if (lens == _Lens.parking && lot != null) {
        _showAnchoredLotPopover(context, lotCode: lot, anchor: anchor);
        return;
      }
      final title = switch (lens) {
        _Lens.parking => 'Parking capacity',
        _Lens.activity => 'Gate activity',
        _Lens.reviews => 'Pending reviews',
        _Lens.health => 'System health',
      };
      showDetailsSheet<void>(
        context,
        title: title,
        width: 520,
        builder: (_) => _Inspector(lens: lens, lot: lot),
      );
    }

    final role = ref.watch(authControllerProvider).role;
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Campus overview',
                style: SentryTheme.display(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: p.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                degraded
                    ? 'Some campus feeds are unavailable'
                    : DateFormat('EEEE, d MMMM yyyy')
                        .format(ManilaTime.toManila(DateTime.now())),
                style: TextStyle(
                  color: degraded ? p.warnText : p.muted,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
        if (!mock)
          OutlinedButton.icon(
            key: const Key('overview_retry_button'),
            onPressed: () {
              ref.read(campusOverviewRevisionProvider.notifier).state++;
              ref
                  .read(desktopOpsControllerProvider.notifier)
                  .refreshRealOpsSnapshot();
            },
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: const Text('Refresh'),
          ),
      ],
    );
    final map = CampusTacticalMap(
      onInspect: (code, anchor) =>
          inspect(_Lens.parking, lot: code, anchor: anchor),
      onOpenParkingMap: DesktopNavTab.parking.isVisibleFor(role)
          ? () => ref.read(selectedDesktopTabProvider.notifier).state =
              DesktopNavTab.parking
          : null,
    );
    final directory = _LotDirectory(
      lots: lots,
      ready: parkingReady,
      onInspect: (code, anchor) =>
          inspect(_Lens.parking, lot: code, anchor: anchor),
      onSummary: () => inspect(_Lens.parking),
    );
    final signals = [
      _Signal(
        icon: Icons.swap_vert_rounded,
        title: 'Gate activity',
        value: latest != null
            ? (latest.label.isNotEmpty
                ? latest.label
                : 'Latest event received')
            : (gates.valueOrNull != null
                ? 'No recent activity'
                : 'Awaiting gate data'),
        onTap: () => inspect(_Lens.activity),
      ),
      _Signal(
        icon: Icons.fact_check_outlined,
        title: 'Review queue',
        value: reviews != null
            ? (reviews == 0 ? 'Queue clear' : '$reviews pending')
            : 'Awaiting review data',
        onTap: () => inspect(_Lens.reviews),
      ),
      _Signal(
        key: const Key('dashboard_system_health_card'),
        icon: Icons.sensors_rounded,
        title: 'System health',
        value: failures > 0
            ? '$failures failed deliveries'
            : switch (health.overallStatus) {
                'healthy' => 'Healthy',
                'degraded' => 'Degraded',
                _ => 'Awaiting telemetry'
              },
        onTap: () => inspect(_Lens.health),
      ),
    ];
    return LayoutBuilder(builder: (context, b) {
      final wide = b.maxWidth >= 780 &&
          b.maxHeight >= 530 &&
          MediaQuery.textScalerOf(context).scale(16) <= 20;
      final winW = MediaQuery.sizeOf(context).width;
      final pad = winW < 640 ? 16.0 : (winW < 1320 ? 24.0 : 32.0);
      final signalBar = Container(
        decoration: BoxDecoration(
          color: const Color(0xFF141417),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: p.isDark ? p.line : const Color(0xFF27272E),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: b.maxWidth >= 650
              ? IntrinsicHeight(
                  child: Row(
                    children: [
                      for (var i = 0; i < signals.length; i++) ...[
                        if (i > 0)
                          const VerticalDivider(
                            color: Colors.white12,
                            width: 1,
                            indent: 14,
                            endIndent: 14,
                          ),
                        Expanded(child: signals[i]),
                      ],
                    ],
                  ),
                )
              : Column(children: signals),
        ),
      );
      if (!wide) {
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1480),
            child: ListView(
              padding: EdgeInsets.fromLTRB(pad, 20, pad, 32),
              children: [
                header,
                const SizedBox(height: 18),
                SizedBox(height: 356, child: map),
                const SizedBox(height: 18),
                directory,
                const SizedBox(height: 16),
                signalBar,
              ],
            ),
          ),
        );
      }
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1480),
          child: Padding(
            padding: EdgeInsets.fromLTRB(pad, 22, pad, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: 18),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 7, child: map),
                      const SizedBox(width: 18),
                      SizedBox(
                        width: (b.maxWidth * .31).clamp(260.0, 394.0),
                        child: directory,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                signalBar,
              ],
            ),
          ),
        ),
      );
    });
  }
}

class _Signal extends StatefulWidget {
  final IconData icon;
  final String title, value;
  final VoidCallback onTap;
  const _Signal({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
  });

  @override
  State<_Signal> createState() => _SignalState();
}

class _SignalState extends State<_Signal> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration:
                SentryMotion.of(context, const Duration(milliseconds: 150)),
            color: _hover
                ? Colors.white.withValues(alpha: 0.07)
                : Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Icon(
                  widget.icon,
                  color: _hover
                      ? SentryColors.crimsonDarkAccent
                      : const Color(0xffe9e3e4),
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: TextStyle(
                          color: _hover
                              ? Colors.white.withValues(alpha: 0.88)
                              : const Color(0xffd3d3d7),
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        widget.value,
                        style: SentryTheme.display(
                          fontSize: 16,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                AnimatedPadding(
                  duration: SentryMotion.of(
                      context, const Duration(milliseconds: 150)),
                  padding: EdgeInsets.only(right: _hover ? 0 : 3),
                  child: Icon(
                    Icons.chevron_right,
                    color: _hover ? Colors.white : Colors.white70,
                    size: 16,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LotDirectory extends StatelessWidget {
  final List<LotSummaryDto> lots;
  final bool ready;
  final void Function(String lotCode, Offset? anchor) onInspect;
  final VoidCallback onSummary;
  const _LotDirectory({
    required this.lots,
    required this.ready,
    required this.onInspect,
    required this.onSummary,
  });
  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final formal = lots.where((l) => !l.isOverflow);
    final total = formal.fold(0, (sum, l) => sum + l.totalSpaces);
    final free = formal.fold(0, (sum, l) => sum + l.trulyAvailableSpaces);
    final unknown = formal.fold(0, (n, l) => n + l.physicalUnknownOrStale);
    Widget lotRow(LotSummaryDto l) => _DirectoryLotRow(
          key: Key('directory_${l.lotCode}'),
          lot: l,
          ready: ready,
          onInspect: onInspect,
        );
    Widget content(bool bounded) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                Expanded(
                    child: Text('Parking availability',
                        style: SentryTheme.display(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: p.text))),
                IconButton(
                    tooltip: 'View capacity breakdown',
                    onPressed: onSummary,
                    icon: const Icon(Icons.pie_chart_outline_rounded, size: 18))
              ]),
              Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(ready && total > 0 ? '$free' : '—',
                        style: SentryTheme.display(
                            fontSize: 44,
                            fontWeight: FontWeight.w700,
                            color: p.text,
                            letterSpacing: -2)),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(
                            ready && total > 0
                                ? 'of $total mapped bays free'
                                : (ready
                                    ? 'No mapped bays'
                                    : 'Awaiting parking lot telemetry'),
                            style: TextStyle(color: p.slate))),
                  ]),
              if (ready && total > 0) ...[
                const SizedBox(height: 8),
                ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                        height: 7,
                        child: Row(children: [
                          if (free > 0)
                            Expanded(
                                flex: free,
                                child: const ColoredBox(
                                    color: SentryColors.crimson,
                                    child: SizedBox.expand())),
                          if (total - free - unknown > 0)
                            Expanded(
                                flex: total - free - unknown,
                                child: ColoredBox(
                                    color: p.muted.withValues(alpha: 0.45),
                                    child: const SizedBox.expand())),
                          if (unknown > 0)
                            Expanded(
                                flex: unknown,
                                child: ColoredBox(
                                    color: p.line,
                                    child: const SizedBox.expand())),
                        ]))),
                const SizedBox(height: 6),
                Text(
                    '${total - free - unknown} unavailable   ·   $unknown unknown',
                    style: TextStyle(color: p.slate, fontSize: 12)),
              ],
              const SizedBox(height: 12),
              const Divider(height: 1),
              for (final l in lots) ...[
                if (bounded)
                  Expanded(child: lotRow(l))
                else
                  SizedBox(height: 52, child: lotRow(l))
              ],
            ]);
    return Material(
        color: p.card,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: p.line)),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(builder: (context, b) {
          return Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              child: content(b.hasBoundedHeight));
        }));
  }
}

class _Inspector extends ConsumerWidget {
  final _Lens lens;
  final String? lot;
  const _Inspector({required this.lens, this.lot});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    switch (lens) {
      case _Lens.parking:
        final parking = ref.watch(campusBaysProvider);
        final spaces = parking.valueOrNull ?? [];
        final lots = campusLotSummaries(spaces);
        if (lot != null) {
          final summary = lots.firstWhere((l) => l.lotCode == lot);
          if (summary.isOverflow) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                      'Overflow parking south of CEAFA. Its position on the plan is approximate.'),
                  if ((parking.valueOrNull != null) && summary.totalSpaces > 0)
                    KeyValueRow(
                        label: 'Reported availability',
                        value: '${summary.trulyAvailableSpaces}'),
                ]);
          }
          if (!(parking.valueOrNull != null)) {
            return const Text('Awaiting parking lot telemetry');
          }
          final bays = spaces.where((s) => s.lotCode == lot).toList();
          if (bays.isEmpty) {
            return const Text('No bay records received for this lot.');
          }
          return _OverviewLotQuickMap(
            lotCode: lot!,
            summary: summary,
            bays: bays,
          );
        }
        return CampusMixDonutCard(
            lotSummaries: lots,
            spaces: spaces,
            hasLiveSnapshot:
                (parking.valueOrNull != null) && spaces.isNotEmpty);
      case _Lens.activity:
        final feed = ref.watch(campusGateEventsProvider);
        final events = feed.valueOrNull;
        if (events == null) {
          return Text(feed.hasError
              ? 'Gate history unavailable. Refresh the dashboard to retry.'
              : 'Awaiting gate data');
        }
        if (events.isEmpty) {
          return const Text('No recent gate activity');
        }
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final e in events)
                SentryRowTile(
                    title: e.label,
                    subtitle: [
                      if (e.direction.isNotEmpty) e.direction,
                      if (e.time != null) ManilaTime.formatDateTime(e.time)
                    ].join(' · ')),
            ]);
      case _Lens.reviews:
        final feed = ref.watch(campusReviewsProvider);
        final queue = feed.valueOrNull;
        if (queue == null) {
          return Text(feed.hasError
              ? 'Reviews unavailable. Refresh the dashboard to retry.'
              : 'Awaiting review data');
        }
        if (queue.total == 0) {
          return const Text('No pending reviews.');
        }
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (queue.total > queue.rows.length)
                Text(
                    'Showing ${queue.rows.length} of ${queue.total} pending reviews'),
              for (final r in queue.rows)
                SentryRowTile(title: r.title, subtitle: r.reason),
            ]);
      case _Lens.health:
        final health = ref.watch(desktopOpsControllerProvider).systemHealth;
        final failures =
            health.deadLetters.where((d) => d.status == 'failed').toList();
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KeyValueRow(
                  label: 'System',
                  value: health.overallStatus == 'unknown'
                      ? 'Awaiting telemetry'
                      : health.overallStatus),
              KeyValueRow(label: 'Scheduler', value: health.schedulerStatus),
              if (failures.isNotEmpty)
                Material(
                  type: MaterialType.transparency,
                  child: ExpansionTile(
                    key: const Key('inspect_failed_deliveries'),
                    title: Text('Failed deliveries (${failures.length})'),
                    children: [
                      for (final d in failures)
                        SentryRowTile(
                            title: d.recipient,
                            subtitle: d.errorMessage,
                            actions: [
                              TextButton(
                                  key: Key('dead_letter_retry_${d.id}'),
                                  onPressed: () async {
                                    final actor = ref
                                        .read(authControllerProvider)
                                        .profile;
                                    if (actor?.role.isAdmin == true) {
                                      await ref
                                          .read(desktopOpsControllerProvider
                                              .notifier)
                                          .retryDeadLetter(d.id, actor: actor!);
                                    }
                                  },
                                  child: const Text('Retry'))
                            ])
                    ]),
                ),
            ]);
    }
  }
}

class _OverviewLotQuickMap extends ConsumerStatefulWidget {
  final String lotCode;
  final LotSummaryDto summary;
  final List<SpaceDto> bays;

  const _OverviewLotQuickMap({
    required this.lotCode,
    required this.summary,
    required this.bays,
  });

  @override
  ConsumerState<_OverviewLotQuickMap> createState() =>
      _OverviewLotQuickMapState();
}

class _OverviewLotQuickMapState extends ConsumerState<_OverviewLotQuickMap> {
  String? _selectedCode;

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final meta = kCampusParkingLots.firstWhere(
      (m) => m.lotCode == widget.lotCode,
      orElse: () => kCampusParkingLots.first,
    );
    final selected =
        widget.bays.where((b) => b.spaceCode == _selectedCode).firstOrNull;

    String bayStatusLabel(SpaceDto bay) {
      if (bay.hasOccupancyConflict) return 'Conflict';
      if (bay.isUnknownOrStale) return 'Unknown';
      if (bay.allocationStatus == 'held') return 'Held (30s)';
      if (bay.isTrulyAvailableForAllocation) return 'Free';
      if (bay.physicalStatus == 'occupied' ||
          bay.allocationStatus == 'assigned') {
        return 'Occupied';
      }
      return 'Unavailable';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 8,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                StatusPill(
                  label: '${widget.summary.trulyAvailableSpaces} free',
                  tone: widget.summary.trulyAvailableSpaces > 0
                      ? PillTone.ok
                      : PillTone.warn,
                ),
                StatusPill(
                  label: '${widget.summary.physicalOccupied} occupied',
                  tone: PillTone.neutral,
                ),
                if (widget.summary.physicalUnknownOrStale > 0)
                  StatusPill(
                    label: '${widget.summary.physicalUnknownOrStale} unknown',
                    tone: PillTone.neutral,
                  ),
                if (widget.summary.conflictCount > 0)
                  StatusPill(
                    label: '${widget.summary.conflictCount} conflicts',
                    tone: PillTone.err,
                  ),
              ],
            ),
            TextButton.icon(
              key: const Key('overview_drawer_open_full_map_btn'),
              onPressed: () {
                Navigator.of(context).maybePop();
                ref.read(lastParkingMapLotProvider.notifier).state =
                    widget.lotCode;
                ref.read(selectedParkingLotProvider.notifier).state =
                    widget.lotCode;
                ref.read(selectedDesktopTabProvider.notifier).state =
                    DesktopNavTab.parking;
              },
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Open full map'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LotBlueprintCanvas(
          lotMeta: meta,
          lotSpaces: widget.bays,
          selectedSpaceCode: _selectedCode,
          awaitingTelemetry: false,
          topInset: 14,
          preferredHeight: 300,
          onSelectSpace: (space) {
            setState(() => _selectedCode = space.spaceCode);
          },
        ),
        const SizedBox(height: 12),
        SentryCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          color: p.subtle,
          child: selected == null
              ? Text(
                  'Tap any bay on the blueprint to inspect its live state (${widget.bays.length} bays mapped).',
                  style: TextStyle(fontSize: 12.5, color: p.muted),
                )
              : Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${selected.spaceCode} · ${selected.compatibility == 'motorcycle_only' ? 'Motorcycle bay' : 'Car bay'}${selected.isAccessiblePwd ? ' · PWD' : ''}',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: p.text,
                            ),
                          ),
                          if (selected.assignedVehicleCode != null ||
                              selected.assignedUserCode != null)
                            Text(
                              [
                                if (selected.assignedVehicleCode != null)
                                  'Vehicle ${selected.assignedVehicleCode}',
                                if (selected.assignedUserCode != null)
                                  'Driver ${selected.assignedUserCode}',
                              ].join(' · '),
                              style: TextStyle(fontSize: 12, color: p.slate),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: bayStatusLabel(selected),
                      tone: selected.hasOccupancyConflict
                          ? PillTone.err
                          : selected.allocationStatus == 'held'
                              ? PillTone.warn
                              : selected.isTrulyAvailableForAllocation
                                  ? PillTone.ok
                                  : PillTone.crimson,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _DirectoryLotRow extends StatefulWidget {
  final LotSummaryDto lot;
  final bool ready;
  final void Function(String lotCode, Offset? anchor) onInspect;

  const _DirectoryLotRow({
    super.key,
    required this.lot,
    required this.ready,
    required this.onInspect,
  });

  @override
  State<_DirectoryLotRow> createState() => _DirectoryLotRowState();
}

class _DirectoryLotRowState extends State<_DirectoryLotRow> {
  bool _hover = false;

  void _handleTap() {
    final box = context.findRenderObject() as RenderBox?;
    final anchor = box?.localToGlobal(box.size.centerLeft(Offset.zero));
    widget.onInspect(widget.lot.lotCode, anchor);
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final l = widget.lot;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _handleTap,
          child: AnimatedContainer(
            duration:
                SentryMotion.of(context, const Duration(milliseconds: 140)),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: _hover ? p.crimsonTint : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  child: Text(
                    l.lotCode,
                    style: SentryTheme.mono(
                      fontSize: 13,
                      color: _hover ? p.crimson : p.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    planNames[l.lotCode] ?? l.lotName,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  l.isOverflow
                      ? 'Aggregate'
                      : !widget.ready
                          ? '—'
                          : l.totalSpaces == 0
                              ? 'Unmapped'
                              : l.totalSpaces == l.physicalUnknownOrStale
                                  ? 'Unknown'
                                  : '${l.trulyAvailableSpaces} free',
                  style: TextStyle(
                    color: _hover ? p.crimsonHover : p.slate,
                    fontSize: 13,
                    fontWeight: _hover ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedPadding(
                  duration: SentryMotion.of(
                      context, const Duration(milliseconds: 140)),
                  padding: EdgeInsets.only(right: _hover ? 0 : 2),
                  child: Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: _hover ? p.crimson : p.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows a dynamic floating preview card anchored near the clicked lot element.
Future<void> _showAnchoredLotPopover(
  BuildContext context, {
  required String lotCode,
  Offset? anchor,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close lot preview',
    barrierColor: Colors.black.withValues(alpha: 0.24),
    transitionDuration: SentryMotion.of(
      context,
      const Duration(milliseconds: 220),
    ),
    pageBuilder: (ctx, animation, secondaryAnimation) {
      final p = SentryPalette.of(ctx);
      final screen = MediaQuery.sizeOf(ctx);
      final cardWidth = lotCode == 'B5'
          ? math.min(440.0, screen.width - 32)
          : math.min(680.0, screen.width - 32);
      final maxHeight = math.min(540.0, screen.height - 32);

      final click = anchor ?? Offset(screen.width / 2, screen.height / 2);
      const margin = 16.0;
      // Prefer opening gently toward the available space next to the click point.
      final preferRight = click.dx < screen.width * 0.52;
      final desiredLeft =
          preferRight ? click.dx + 14 : click.dx - cardWidth - 14;
      final desiredTop = click.dy - 90;
      final left = desiredLeft
          .clamp(
            margin,
            math.max(margin, screen.width - cardWidth - margin),
          )
          .toDouble();
      final top = desiredTop
          .clamp(
            margin,
            math.max(margin, screen.height - maxHeight - margin),
          )
          .toDouble();

      final relX =
          (((click.dx - left) / cardWidth) * 2 - 1).clamp(-1.0, 1.0);
      final relY =
          (((click.dy - top) / maxHeight) * 2 - 1).clamp(-1.0, 1.0);
      final scaleAnim = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeInCubic,
      );

      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.of(ctx).maybePop(),
        },
        child: Focus(
          autofocus: true,
          child: Stack(
            children: [
              Positioned(
                left: left,
                top: top,
                width: cardWidth,
                child: FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.88, end: 1.0)
                        .animate(scaleAnim),
                    alignment: Alignment(relX, relY),
                    child: Material(
                      color: Colors.transparent,
                      child: Container(
                        constraints: BoxConstraints(maxHeight: maxHeight),
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: p.card,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: p.line),
                          boxShadow: p.shadowRaised,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              height: 3.5,
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    SentryColors.crimson,
                                    SentryColors.crimsonDeep,
                                  ],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                20,
                                14,
                                12,
                                12,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.crimsonTint,
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(
                                        color: p.crimson.withValues(alpha: 0.3),
                                      ),
                                    ),
                                    child: Text(
                                      lotCode,
                                      style: SentryTheme.mono(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: p.crimson,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      planNames[lotCode] ?? lotCode,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: SentryTheme.display(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        color: p.text,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Close (Esc)',
                                    onPressed: () =>
                                        Navigator.of(ctx).maybePop(),
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                                ],
                              ),
                            ),
                            Divider(height: 1, color: p.line),
                            Flexible(
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.all(20),
                                child: _Inspector(
                                  lens: _Lens.parking,
                                  lot: lotCode,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
    transitionBuilder: (_, __, ___, child) => child,
  );
}
