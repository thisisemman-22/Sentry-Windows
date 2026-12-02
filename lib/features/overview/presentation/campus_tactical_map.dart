import 'package:flutter/material.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import 'campus_aerial_painter.dart';

/// Both the map and the adjacent list open the same live lot inspector.
class CampusTacticalMap extends StatelessWidget {
  final ValueChanged<String> onInspect;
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
                          child: Tooltip(
                            message:
                                'Inspect ${entry.key} · ${planNames[entry.key]}',
                            child: Material(
                              color: entry.key == 'B5'
                                  ? p.card
                                  : SentryColors.crimson,
                              elevation: 2,
                              shadowColor: Colors.black26,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                                side: BorderSide(
                                  color: entry.key == 'B5'
                                      ? p.crimson
                                      : SentryColors.crimsonDeep,
                                ),
                              ),
                              child: InkWell(
                                key: Key('tactical_lot_${entry.key}'),
                                onTap: () => onInspect(entry.key),
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 7,
                                  ),
                                  child: Text(
                                    '${entry.key}  ${planNames[entry.key]}',
                                    style: SentryTheme.display(
                                      fontSize: 12.5,
                                      color: entry.key == 'B5'
                                          ? p.crimsonHover
                                          : Colors.white,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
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
                      'Click a lot badge to inspect · B5 off-plan',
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
