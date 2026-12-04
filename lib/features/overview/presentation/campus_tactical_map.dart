import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../shared/models/parking_models.dart';
import 'campus_aerial_painter.dart';

/// Unified campus parking availability & tactical map; clicking any lot pin
/// opens an anchored bay-preview popover near the click.
class CampusTacticalMap extends StatelessWidget {
  final List<LotSummaryDto> lots;
  final bool ready;
  final void Function(String lotCode, Offset? anchor) onInspect;
  final VoidCallback? onOpenParkingMap;
  final VoidCallback? onSummary;

  const CampusTacticalMap({
    super.key,
    this.lots = const [],
    this.ready = false,
    required this.onInspect,
    this.onOpenParkingMap,
    this.onSummary,
  });

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final ink = p.text;
    final paper = p.card;
    final formal = lots.where((l) => !l.isOverflow);
    final total = formal.fold(0, (sum, l) => sum + l.totalSpaces);
    final free = formal.fold(0, (sum, l) => sum + l.trulyAvailableSpaces);
    final unknown = formal.fold(0, (n, l) => n + l.physicalUnknownOrStale);
    final unavailable = math.max(0, total - free - unknown);
    final lotByCode = {for (final l in lots) l.lotCode: l};

    Widget buildAvailabilitySummary() {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            ready && total > 0 ? '$free' : '—',
            style: SentryTheme.display(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: p.crimson,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              ready && total > 0
                  ? 'of $total bays free'
                  : (ready
                      ? 'No mapped bays'
                      : 'Awaiting parking lot telemetry'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.slate, fontSize: 13),
            ),
          ),
          if (ready && total > 0) ...[
            const SizedBox(width: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                width: 112,
                height: 6,
                child: Row(
                  children: [
                    if (free > 0)
                      Expanded(
                        flex: free,
                        child: const ColoredBox(
                          color: SentryColors.crimson,
                          child: SizedBox.expand(),
                        ),
                      ),
                    if (unavailable > 0)
                      Expanded(
                        flex: unavailable,
                        child: ColoredBox(
                          color: p.muted.withValues(alpha: 0.45),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    if (unknown > 0)
                      Expanded(
                        flex: unknown,
                        child: ColoredBox(
                          color: p.line,
                          child: const SizedBox.expand(),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (onSummary != null)
            IconButton(
              tooltip: 'View capacity breakdown',
              onPressed: onSummary,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.pie_chart_outline_rounded, size: 18),
            ),
        ],
      );
    }

    return Semantics(
      container: true,
      label: 'Alangilan campus parking plan',
      child: Container(
        decoration: BoxDecoration(
          color: paper,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 10),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final inline = constraints.maxWidth >= 720;
                  final titleBlock = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.map_outlined, color: p.crimson, size: 19),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Parking availability',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: SentryTheme.display(
                                fontSize: 18.5,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                            Text(
                              'Alangilan campus',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: p.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                  final openMapBtn = onOpenParkingMap != null
                      ? TextButton.icon(
                          key: const Key('overview_open_parking_map_btn'),
                          onPressed: onOpenParkingMap,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            foregroundColor: p.crimsonHover,
                          ),
                          icon: const Icon(
                            Icons.arrow_outward_rounded,
                            size: 15,
                          ),
                          label: const Text('Open parking map'),
                        )
                      : null;

                  if (inline) {
                    return Row(
                      children: [
                        titleBlock,
                        const SizedBox(width: 18),
                        Container(width: 1, height: 28, color: p.line),
                        const SizedBox(width: 16),
                        Expanded(child: buildAvailabilitySummary()),
                        if (openMapBtn != null) ...[
                          const SizedBox(width: 8),
                          openMapBtn,
                        ],
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: titleBlock),
                          if (openMapBtn != null) openMapBtn,
                        ],
                      ),
                      const SizedBox(height: 8),
                      buildAvailabilitySummary(),
                    ],
                  );
                },
              ),
            ),
            Divider(height: 1, color: p.line),
            Expanded(
              child: LayoutBuilder(
                builder: (context, b) {
                  final t = CampusPlanTransform(b.biggest);
                  return Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      Positioned.fill(
                        child: ClipRect(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: CampusAerialPainter(dark: p.isDark),
                            ),
                          ),
                        ),
                      ),
                      for (final entry in planCenters.entries)
                        Builder(builder: (context) {
                          final pt = t.project(entry.value);
                          return Positioned(
                            left: (pt.dx - 78).clamp(
                              8.0,
                              math.max(8.0, b.maxWidth - 236.0),
                            ),
                            top: (pt.dy - 15).clamp(
                              8.0,
                              math.max(8.0, b.maxHeight - 36.0),
                            ),
                            child: _TacticalLotBadge(
                              lotCode: entry.key,
                              zoneName: planNames[entry.key] ?? entry.key,
                              summary: lotByCode[entry.key],
                              ready: ready,
                              onInspect: onInspect,
                            ),
                          );
                        }),
                    ],
                  );
                },
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: p.subtle.withValues(alpha: 0.65),
                border: Border(top: BorderSide(color: p.line)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _LegendDot(color: p.ok, label: 'Available'),
                      _LegendDot(color: p.warn, label: 'Tight'),
                      _LegendDot(color: p.err, label: 'Full'),
                      Text(
                        'Click any lot pin to inspect bays',
                        style: TextStyle(color: p.slate, fontSize: 12),
                      ),
                    ],
                  ),
                  Text(
                    ready && total > 0
                        ? '$unavailable unavailable · $unknown unknown'
                        : 'B5 overflow south of CEAFA',
                    style: TextStyle(color: p.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label, style: TextStyle(color: p.slate, fontSize: 12)),
      ],
    );
  }
}

class _TacticalLotBadge extends StatefulWidget {
  final String lotCode;
  final String zoneName;
  final LotSummaryDto? summary;
  final bool ready;
  final void Function(String lotCode, Offset? anchor) onInspect;

  const _TacticalLotBadge({
    required this.lotCode,
    required this.zoneName,
    this.summary,
    this.ready = false,
    required this.onInspect,
  });

  @override
  State<_TacticalLotBadge> createState() => _TacticalLotBadgeState();
}

class _TacticalLotBadgeState extends State<_TacticalLotBadge> {
  bool _hover = false;

  void _handleTap() {
    final box = context.findRenderObject() as RenderBox?;
    final anchor = box?.localToGlobal(box.size.center(Offset.zero));
    widget.onInspect(widget.lotCode, anchor);
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final isB5 = widget.lotCode == 'B5';
    final s = widget.summary;
    final String availabilityText;
    final Color dotColor;
    final String tooltipText;

    if (isB5) {
      if (widget.ready && s != null && s.totalSpaces > 0) {
        availabilityText = '${s.trulyAvailableSpaces} free';
        tooltipText =
            'Preview ${widget.lotCode} · ${widget.zoneName} — ${s.trulyAvailableSpaces} reported free';
      } else {
        availabilityText = 'Aggregate';
        tooltipText = 'Preview ${widget.lotCode} · ${widget.zoneName}';
      }
      dotColor = p.muted;
    } else if (!widget.ready) {
      availabilityText = '—';
      dotColor = p.muted;
      tooltipText =
          'Preview ${widget.lotCode} · ${widget.zoneName} (awaiting telemetry)';
    } else if (s == null || s.totalSpaces == 0) {
      availabilityText = 'Unmapped';
      dotColor = p.muted;
      tooltipText = 'Preview ${widget.lotCode} · ${widget.zoneName} (unmapped)';
    } else if (s.physicalUnknownOrStale == s.totalSpaces) {
      availabilityText = 'Unknown';
      dotColor = p.muted;
      tooltipText = 'Preview ${widget.lotCode} · ${widget.zoneName} (unknown)';
    } else {
      final avail = s.trulyAvailableSpaces;
      availabilityText = '$avail free';
      dotColor = avail == 0
          ? SentryColors.errLight
          : (avail / s.totalSpaces <= 0.20
              ? SentryColors.warnLight
              : SentryColors.okLight);
      tooltipText =
          'Preview ${widget.lotCode} · ${widget.zoneName} — $avail of ${s.totalSpaces} bays free';
    }

    return Tooltip(
      message: tooltipText,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedScale(
          scale: _hover ? 1.05 : 1.0,
          duration: SentryMotion.of(context, const Duration(milliseconds: 140)),
          curve: Curves.easeOutCubic,
          child: Material(
            color: isB5
                ? (_hover ? p.crimsonTint : p.card)
                : (_hover ? SentryColors.crimsonHover : SentryColors.crimson),
            elevation: _hover ? 6 : 2,
            shadowColor: _hover
                ? SentryColors.crimson.withValues(alpha: 0.36)
                : Colors.black26,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(
                color: isB5 ? p.crimson : SentryColors.crimsonDeep,
                width: _hover ? 1.5 : 1.0,
              ),
            ),
            child: InkWell(
              key: Key('tactical_lot_${widget.lotCode}'),
              onTap: _handleTap,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${widget.lotCode} ${widget.zoneName}',
                      style: SentryTheme.display(
                        fontSize: 12,
                        color: isB5 ? p.crimsonHover : Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      key: Key('tactical_lot_availability_${widget.lotCode}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isB5
                            ? p.subtle
                            : Colors.white.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            availabilityText,
                            style: SentryTheme.mono(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isB5 ? p.text : SentryColors.lightText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
