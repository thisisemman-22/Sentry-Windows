import 'package:flutter/material.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import 'campus_aerial_painter.dart';

/// Both the map and the adjacent list open the same live lot inspector.
class CampusTacticalMap extends StatelessWidget {
  final ValueChanged<String> onInspect;
  const CampusTacticalMap({super.key, required this.onInspect});

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final ink = p.isDark ? const Color(0xfff1f6ee) : const Color(0xff203a33);
    final paper = p.isDark ? const Color(0xff213532) : const Color(0xfff8faf4);
    return Semantics(
        container: true,
        label: 'Alangilan campus parking plan',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: ColoredBox(
              color: paper,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
                        child: Row(children: [
                          Icon(Icons.map_outlined, color: ink, size: 19),
                          const SizedBox(width: 9),
                          Expanded(
                              child: Text('Alangilan campus',
                                  style: SentryTheme.display(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                      color: ink))),
                          Tooltip(
                              message:
                                  'Site plan based on the annotated campus reference. B5 is approximately south of CEAFA.',
                              child: Icon(Icons.info_outline,
                                  size: 17, color: ink)),
                        ])),
                    Expanded(child: LayoutBuilder(builder: (context, b) {
                      final t = CampusPlanTransform(b.biggest);
                      return Stack(clipBehavior: Clip.hardEdge, children: [
                        Positioned.fill(
                            child: ClipRect(
                                child: RepaintBoundary(
                                    child: CustomPaint(
                                        painter: CampusAerialPainter(
                                            dark: p.isDark))))),
                        for (final entry in planCenters.entries)
                          Positioned(
                              left: t.project(entry.value).dx - 22,
                              top: t.project(entry.value).dy - 17,
                              child: Tooltip(
                                  message:
                                      'Inspect ${entry.key} · ${planNames[entry.key]}',
                                  child: Material(
                                      color: entry.key == 'B5'
                                          ? paper
                                          : const Color(0xff203a33),
                                      elevation: 2,
                                      shadowColor: Colors.black38,
                                      borderRadius: BorderRadius.circular(8),
                                      child: InkWell(
                                          key: Key('tactical_lot_${entry.key}'),
                                          onTap: () => onInspect(entry.key),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 9,
                                                      vertical: 8),
                                              child: Text(
                                                  '${entry.key}  ${planNames[entry.key]}',
                                                  style: SentryTheme.display(
                                                      fontSize: 13,
                                                      color: entry.key == 'B5'
                                                          ? ink
                                                          : Colors.white,
                                                      fontWeight: FontWeight
                                                          .w800))))))),
                      ]);
                    })),
                    Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        child: Row(children: [
                          Icon(Icons.layers_outlined, size: 15, color: ink),
                          const SizedBox(width: 6),
                          Expanded(
                              child: Text('Campus schematic',
                                  style: TextStyle(color: ink, fontSize: 12))),
                          Text('B5 location approximate',
                              style: TextStyle(color: ink, fontSize: 12)),
                        ])),
                  ])),
        ));
  }
}
