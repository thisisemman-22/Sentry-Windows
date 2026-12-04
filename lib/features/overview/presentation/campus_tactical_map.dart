import 'package:flutter/material.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import 'campus_aerial_painter.dart';

/// Both the map and the adjacent list open an anchored lot popover near the click.
class CampusTacticalMap extends StatelessWidget {
  final void Function(String lotCode, Offset? anchor) onInspect;
  final VoidCallback? onOpenParkingMap;

  const CampusTacticalMap({
    super.key,
    required this.onInspect,
    this.onOpenParkingMap,
  });

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final ink = p.text;
    final paper = p.card;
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
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
              child: Row(
                children: [
                  Icon(Icons.map_outlined, color: p.crimson, size: 19),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Alangilan campus',
                      style: SentryTheme.display(
                        fontSize: 18.5,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                  ),
                  if (onOpenParkingMap != null)
                    TextButton.icon(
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
                      icon: const Icon(Icons.arrow_outward_rounded, size: 15),
                      label: const Text('Open parking map'),
                    ),
                ],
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
                        Positioned(
                          left: t.project(entry.value).dx - 22,
                          top: t.project(entry.value).dy - 17,
                          child: _TacticalLotBadge(
                            lotCode: entry.key,
                            zoneName: planNames[entry.key] ?? entry.key,
                            onInspect: onInspect,
                          ),
                        ),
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
              child: Row(
                children: [
                  Icon(Icons.layers_outlined, size: 14, color: p.crimson),
                  const SizedBox(width: 7),
                  Text(
                    'Campus schematic',
                    style: TextStyle(color: p.slate, fontSize: 12),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Click a lot badge to preview · B5 off-plan',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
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

class _TacticalLotBadge extends StatefulWidget {
  final String lotCode;
  final String zoneName;
  final void Function(String lotCode, Offset? anchor) onInspect;

  const _TacticalLotBadge({
    required this.lotCode,
    required this.zoneName,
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
    return Tooltip(
      message: 'Preview ${widget.lotCode} · ${widget.zoneName}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedScale(
          scale: _hover ? 1.07 : 1.0,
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
                  horizontal: 9,
                  vertical: 7,
                ),
                child: Text(
                  '${widget.lotCode}  ${widget.zoneName}',
                  style: SentryTheme.display(
                    fontSize: 12.5,
                    color: isB5 ? p.crimsonHover : Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
