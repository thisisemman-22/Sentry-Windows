import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/motion/motion.dart';
import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/ui/sentry_ui.dart';
import '../../../core/widgets/vehicle_top_down_svg.dart';
import '../../../shared/models/parking_models.dart';

/// Interactive overhead blueprint canvas for BatStateU Alangilan Campus
/// Parking Lots `B1–B5`, aligned to the updated vector site plans:
/// - `B1` (CET): 50 bays (`L1–L21`, `R1–R19` car, `M1–M10` moto)
/// - `B2` (STEER Hub): 27 bays (`L1–L11`, `M1–M5` parallel, `R1–R11`)
/// - `B3` (Sparta Gym): 23 bays (`L1–L10` w/ PWD `L10`, `M1–M4` parallel, `R1–R9`)
/// - `B4` (Albert Einstein Building): 27 bays (`M1–M9` moto, `L1–L8`, `R1–R10` car)
/// - `B5` (Overflow): aggregate pooled capacity zone
class LotBlueprintCanvas extends StatefulWidget {
  final ParkingLotZoneMeta lotMeta;
  final List<SpaceDto> lotSpaces;
  final String? selectedSpaceCode;
  final bool awaitingTelemetry;
  final ValueChanged<SpaceDto> onSelectSpace;
  final VoidCallback? onRetryTelemetry;
  final double topInset;
  final double? preferredHeight;

  const LotBlueprintCanvas({
    super.key,
    required this.lotMeta,
    required this.lotSpaces,
    required this.selectedSpaceCode,
    required this.awaitingTelemetry,
    required this.onSelectSpace,
    this.onRetryTelemetry,
    this.topInset = 24.0,
    this.preferredHeight,
  });

  @override
  State<LotBlueprintCanvas> createState() => _LotBlueprintCanvasState();
}

class _LotBlueprintCanvasState extends State<LotBlueprintCanvas>
    with SingleTickerProviderStateMixin {
  final TransformationController _transformCtrl = TransformationController();
  late final AnimationController _zoomAnimCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<Matrix4>? _zoomAnim;

  @override
  void initState() {
    super.initState();
    _zoomAnimCtrl.addListener(() {
      if (_zoomAnim != null) {
        _transformCtrl.value = _zoomAnim!.value;
      }
    });
  }

  @override
  void didUpdateWidget(covariant LotBlueprintCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lotMeta.lotCode != widget.lotMeta.lotCode) {
      _zoomAnimCtrl.stop();
      _transformCtrl.value = Matrix4.identity();
    }
  }

  @override
  void dispose() {
    _zoomAnimCtrl.dispose();
    _transformCtrl.dispose();
    super.dispose();
  }

  void _animateToMatrix(Matrix4 target) {
    if (SentryMotion.reduced(context)) {
      _transformCtrl.value = target;
      return;
    }
    _zoomAnim = Matrix4Tween(
      begin: _transformCtrl.value.clone(),
      end: target,
    ).animate(
      CurvedAnimation(parent: _zoomAnimCtrl, curve: Curves.easeOutCubic),
    );
    _zoomAnimCtrl.forward(from: 0);
  }

  void _zoomBy(double factor) {
    final next = _transformCtrl.value.clone()
      ..scaleByDouble(factor, factor, 1.0, 1.0);
    final currentScale = next.getMaxScaleOnAxis();
    if (currentScale < 0.45 || currentScale > 2.2) {
      return;
    }
    _animateToMatrix(next);
  }

  void _resetZoom() {
    _animateToMatrix(Matrix4.identity());
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) {
      return;
    }
    final ctrlPressed = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    if (!ctrlPressed) {
      // Plain mouse wheel scrolls the outer ScreenScaffold page cleanly.
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (resolved) {
        final scroll = resolved as PointerScrollEvent;
        _zoomBy(scroll.scrollDelta.dy < 0 ? 1.12 : 0.89);
      },
    );
  }

  SpaceDto _findOrPlaceholder({
    required String spaceCode,
    required String slotLabel,
    String? altSlotLabel,
    SpaceSlotCategory category = SpaceSlotCategory.formal,
    String compatibility = 'car_only',
    bool isPwd = false,
  }) {
    final lotCode = widget.lotMeta.lotCode;
    final targetLabel = slotLabel.toUpperCase();
    final targetAlt = altSlotLabel?.toUpperCase();
    for (final s in widget.lotSpaces) {
      if (s.spaceCode == spaceCode) {
        return s;
      }
      if (s.lotCode == lotCode) {
        final labelUpper = s.slotLabel.toUpperCase();
        if (labelUpper == targetLabel ||
            (targetAlt != null && labelUpper == targetAlt)) {
          return s;
        }
      }
    }
    return SpaceDto(
      spaceId: 'wireframe-$spaceCode',
      spaceCode: spaceCode,
      lotCode: lotCode,
      slotLabel: slotLabel,
      slotCategory: category,
      isAccessiblePwd: isPwd,
      compatibility: compatibility,
      physicalStatus: widget.awaitingTelemetry ? 'awaiting' : 'unknown',
      allocationStatus: 'unassigned',
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final lotCode = widget.lotMeta.lotCode;
    final zoneDisplayName = widget.lotMeta.resolveName(widget.lotSpaces);
    final canvasBg = Color.lerp(p.card, p.lotGround, p.isDark ? 0.55 : 0.45)!;

    return LayoutBuilder(
      builder: (context, constraints) {
        final canvasHeight = widget.preferredHeight ??
            (constraints.maxWidth < 700 ? 480.0 : 620.0);
        final legendChips = [
          if (!widget.awaitingTelemetry) ...[
            LegendDot(color: p.ok, label: 'Free'),
            LegendDot(color: p.warn, label: 'Held 30s'),
            LegendDot(color: p.crimson, label: 'Occupied'),
            LegendDot(color: p.err, label: 'Conflict'),
          ] else ...[
            LegendDot(color: p.muted, label: 'Awaiting telemetry'),
          ],
          const LegendDot(color: Color(0xFF0284C7), label: 'PWD / Accessible'),
          const LegendDot(color: Color(0xFF7C3AED), label: 'Motorcycle'),
          if (!widget.awaitingTelemetry)
            LegendDot(
              color: p.muted.withValues(alpha: 0.55),
              label: 'Unknown',
            ),
        ];

        final zoomStrip = Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: BoxDecoration(
            color: p.subtle,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: const Key('blueprint_zoom_out_btn'),
                tooltip: 'Zoom out',
                constraints: const BoxConstraints(minWidth: 32, minHeight: 30),
                padding: EdgeInsets.zero,
                onPressed: () => _zoomBy(0.85),
                icon: const Icon(Icons.remove_rounded, size: 17),
              ),
              TextButton(
                key: const Key('blueprint_reset_zoom_btn'),
                onPressed: _resetZoom,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  'Reset',
                  style: SentryTheme.mono(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
              ),
              IconButton(
                key: const Key('blueprint_zoom_in_btn'),
                tooltip: 'Zoom in',
                constraints: const BoxConstraints(minWidth: 32, minHeight: 30),
                padding: EdgeInsets.zero,
                onPressed: () => _zoomBy(1.18),
                icon: const Icon(Icons.add_rounded, size: 17),
              ),
            ],
          ),
        );

        final viewport = Listener(
          onPointerSignal: _handlePointerSignal,
          child: Container(
            height: lotCode == 'B5' ? null : canvasHeight,
            constraints:
                lotCode == 'B5' ? const BoxConstraints(minHeight: 300) : null,
            color: canvasBg,
            child: Stack(
              children: [
                if (lotCode == 'B5')
                  Padding(
                    padding: EdgeInsets.fromLTRB(22, widget.topInset, 22, 24),
                    child: _buildLotB5OverflowGrid(context, p),
                  )
                else
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _transformCtrl,
                      builder: (context, plan) {
                        final matrix = _transformCtrl.value;
                        return ClipRect(
                          child: GestureDetector(
                            onPanUpdate: matrix.getMaxScaleOnAxis() <= 1
                                ? null
                                : (event) {
                                    final next = matrix.clone();
                                    next.setEntry(
                                      0,
                                      3,
                                      (next.entry(0, 3) + event.delta.dx).clamp(
                                        -constraints.maxWidth,
                                        constraints.maxWidth,
                                      ),
                                    );
                                    next.setEntry(
                                      1,
                                      3,
                                      (next.entry(1, 3) + event.delta.dy).clamp(
                                        -canvasHeight,
                                        canvasHeight,
                                      ),
                                    );
                                    _transformCtrl.value = next;
                                  },
                            child: Transform(
                              alignment: Alignment.center,
                              transform: matrix,
                              child: FittedBox(
                                fit: BoxFit.contain,
                                child: plan,
                              ),
                            ),
                          ),
                        );
                      },
                      child: Padding(
                        padding:
                            EdgeInsets.fromLTRB(20, widget.topInset, 20, 20),
                        child: switch (lotCode) {
                          'B1' => _buildLotB1Schematic(context, p),
                          'B2' => _buildLotB2Schematic(context, p),
                          'B3' => _buildLotB3Schematic(context, p),
                          _ => _buildLotB4Schematic(context, p),
                        },
                      ),
                    ),
                  ),
                if (widget.awaitingTelemetry)
                  Positioned.fill(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: SentryCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 26,
                            vertical: 22,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: SentryColors.crimson.withValues(
                                      alpha: p.isDark ? 0.20 : 0.08,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.local_parking_rounded,
                                    color: SentryColors.crimson,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Awaiting lot telemetry',
                                  textAlign: TextAlign.center,
                                  style: SentryTheme.display(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: p.text,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Waiting for live bay availability for Lot $lotCode ($zoneDisplayName). Clean wireframe is shown below without mock occupancy.',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                if (widget.onRetryTelemetry != null) ...[
                                  const SizedBox(height: 14),
                                  OutlinedButton.icon(
                                    key: const Key('parking_retry_button'),
                                    onPressed: widget.onRetryTelemetry,
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Retry'),
                                  ),
                                ],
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

        final footer = Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: p.card,
            border: Border(top: BorderSide(color: p.line)),
          ),
          child: constraints.maxWidth < 760
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: legendChips,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          'Ctrl + Wheel to zoom',
                          style: TextStyle(fontSize: 11.5, color: p.muted),
                        ),
                        const SizedBox(width: 10),
                        zoomStrip,
                      ],
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: legendChips,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Ctrl + Wheel to zoom',
                      style: TextStyle(fontSize: 11.5, color: p.muted),
                    ),
                    const SizedBox(width: 12),
                    zoomStrip,
                  ],
                ),
        );

        return Container(
          decoration: BoxDecoration(
            color: canvasBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              viewport,
              footer,
            ],
          ),
        );
      },
    );
  }

  Widget _bayTile(
    SpaceDto space, {
    required double width,
    required double height,
    bool verticalBay = false,
    bool compactMoto = false,
  }) {
    return _BlueprintSlotTile(
      space: space,
      width: width,
      height: height,
      verticalBay: verticalBay,
      compactMoto: compactMoto,
      selected: space.spaceCode == widget.selectedSpaceCode,
      awaitingTelemetry: widget.awaitingTelemetry,
      onTap: () => widget.onSelectSpace(space),
    );
  }

  /// Lot B1 — College of Engineering Technology (`4.svg`, 50 formal bays):
  /// - Left wing: `L5..L1`
  /// - Mid-left double column: `L13..L6` + `L21..L14`
  /// - Mid-right double column: `R6..R1` + `R12..R7`
  /// - Upper-right notched motorcycle strip: `M10..M1`
  /// - Far-right lower wing: `R19..R13`
  Widget _buildLotB1Schematic(BuildContext context, SentryPalette p) {
    const double carW = 104;
    const double carH = 42;
    const double gapY = 3;
    const double motoW = 68;
    const double motoH = 22;
    const double motoGap = 2;

    Widget carCol(String prefix, int topIdx, int bottomIdx) {
      final count = topIdx - bottomIdx + 1;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(height: gapY),
            _bayTile(
              _findOrPlaceholder(
                spaceCode: 'B1-$prefix${topIdx - i}',
                slotLabel: '$prefix${topIdx - i}',
              ),
              width: carW,
              height: carH,
            ),
          ],
        ],
      );
    }

    final motoCol = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 10; i >= 1; i--) ...[
          if (i < 10) const SizedBox(height: motoGap),
          _bayTile(
            _findOrPlaceholder(
              spaceCode: 'B1-M$i',
              slotLabel: 'M$i',
              compatibility: 'motorcycle_only',
            ),
            width: motoW,
            height: motoH,
            compactMoto: true,
          ),
        ],
      ],
    );

    const double boardW = 1140;
    const double boardH = 560;
    const double bottomY = 532; // bottom alignment for L6, L14, R13
    const double notchY = 248;

    return SizedBox(
      width: boardW,
      height: boardH,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _LotPerimeterPainter(
                color: p.muted.withValues(alpha: 0.28),
                polygon: const [
                  Offset(18, 22),
                  Offset(992, 22),
                  Offset(992, notchY),
                  Offset(1122, notchY),
                  Offset(1122, 548),
                  Offset(18, 548),
                ],
              ),
            ),
          ),
          // L5..L1 (left wing, slightly elevated above bottom edge)
          Positioned(
            left: 42,
            top: 238,
            child: carCol('L', 5, 1),
          ),
          // L13..L6 (8 bays, bottom at bottomY)
          Positioned(
            left: 244,
            top: bottomY - (8 * carH + 7 * gapY),
            child: carCol('L', 13, 6),
          ),
          // L21..L14 (adjacent right of L13..L6)
          Positioned(
            left: 244 + carW + 6,
            top: bottomY - (8 * carH + 7 * gapY),
            child: carCol('L', 21, 14),
          ),
          // R6..R1 (top-aligned with L13/L21)
          Positioned(
            left: 580,
            top: bottomY - (8 * carH + 7 * gapY),
            child: carCol('R', 6, 1),
          ),
          // R12..R7 (adjacent right of R6..R1)
          Positioned(
            left: 580 + carW + 6,
            top: bottomY - (8 * carH + 7 * gapY),
            child: carCol('R', 12, 7),
          ),
          // M10..M1 (motorcycle strip tucked inside upper-right perimeter notch)
          Positioned(
            left: 906,
            top: 32,
            child: motoCol,
          ),
          // R19..R13 (far-right lower column)
          Positioned(
            left: 1004,
            top: bottomY - (7 * carH + 6 * gapY),
            child: carCol('R', 19, 13),
          ),
        ],
      ),
    );
  }

  /// Lot B2 — STEER Hub (`1.svg`, 27 formal car bays):
  /// - Left column: `L11..L1` (11 car)
  /// - Center parallel column: `M5..M1` (5 parallel vertical car bays)
  /// - Right column: `R11..R1` (11 car)
  Widget _buildLotB2Schematic(BuildContext context, SentryPalette p) {
    const double carW = 126;
    const double carH = 42;
    const double gapY = 3;
    const double midW = 66;
    const double midH = 84;
    const double midGap = 3;
    const double boardW = 680;
    const double boardH = 548;
    const double topY = 34;
    const double bottomY = topY + 11 * carH + 10 * gapY;

    Widget edgeCol(String prefix) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 11; i >= 1; i--) ...[
              if (i < 11) const SizedBox(height: gapY),
              _bayTile(
                _findOrPlaceholder(
                  spaceCode: 'B2-$prefix$i',
                  slotLabel: '$prefix$i',
                ),
                width: carW,
                height: carH,
              ),
            ],
          ],
        );

    final midCol = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 5; i >= 1; i--) ...[
          if (i < 5) const SizedBox(height: midGap),
          _bayTile(
            _findOrPlaceholder(
              spaceCode: 'B2-M$i',
              slotLabel: 'M$i',
            ),
            width: midW,
            height: midH,
            verticalBay: true,
          ),
        ],
      ],
    );

    return SizedBox(
      width: boardW,
      height: boardH,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _LotPerimeterPainter(
                color: p.muted.withValues(alpha: 0.28),
                polygon: const [
                  Offset(24, 16),
                  Offset(656, 16),
                  Offset(656, 532),
                  Offset(24, 532),
                ],
              ),
            ),
          ),
          Positioned(left: 48, top: topY, child: edgeCol('L')),
          Positioned(
            left: (boardW - midW) / 2,
            top: bottomY - (5 * midH + 4 * midGap),
            child: midCol,
          ),
          Positioned(right: 48, top: topY, child: edgeCol('R')),
        ],
      ),
    );
  }

  /// Lot B3 — Sparta Gym (`2.svg`, 23 formal car bays):
  /// - Left column: `L10` (PWD) down to `L1` (10 car)
  /// - Center parallel column: `M4..M1` (4 parallel vertical car bays)
  /// - Right column: `R9..R1` (9 car, top-aligned with `L10`)
  Widget _buildLotB3Schematic(BuildContext context, SentryPalette p) {
    const double carW = 126;
    const double carH = 42;
    const double gapY = 3;
    const double midW = 66;
    const double midH = 86;
    const double midGap = 3;
    const double boardW = 680;
    const double boardH = 510;
    const double topY = 36;
    const double rightBottomY = topY + 9 * carH + 8 * gapY;

    final leftCol = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 10; i >= 1; i--) ...[
          if (i < 10) const SizedBox(height: gapY),
          _bayTile(
            _findOrPlaceholder(
              spaceCode: 'B3-L$i',
              slotLabel: 'L$i',
              isPwd: i == 10,
            ),
            width: carW,
            height: carH,
          ),
        ],
      ],
    );

    final midCol = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 4; i >= 1; i--) ...[
          if (i < 4) const SizedBox(height: midGap),
          _bayTile(
            _findOrPlaceholder(
              spaceCode: 'B3-M$i',
              slotLabel: 'M$i',
            ),
            width: midW,
            height: midH,
            verticalBay: true,
          ),
        ],
      ],
    );

    final rightCol = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 9; i >= 1; i--) ...[
          if (i < 9) const SizedBox(height: gapY),
          _bayTile(
            _findOrPlaceholder(
              spaceCode: 'B3-R$i',
              slotLabel: 'R$i',
            ),
            width: carW,
            height: carH,
          ),
        ],
      ],
    );

    return SizedBox(
      width: boardW,
      height: boardH,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _LotPerimeterPainter(
                color: p.muted.withValues(alpha: 0.28),
                polygon: const [
                  Offset(24, 16),
                  Offset(656, 16),
                  Offset(656, 494),
                  Offset(24, 494),
                ],
              ),
            ),
          ),
          Positioned(left: 48, top: topY, child: leftCol),
          Positioned(
            left: (boardW - midW) / 2,
            top: rightBottomY - (4 * midH + 3 * midGap),
            child: midCol,
          ),
          Positioned(right: 48, top: topY, child: rightCol),
        ],
      ),
    );
  }

  /// Lot B4 — Albert Einstein Building (`3.svg`, 27 formal bays):
  /// - Far-left motorcycle strip: `M9..M1` (9 moto)
  /// - Left-center car column: `L8..L1` (8 car)
  /// - Right car column: `R10..R1` (10 car)
  /// - Bottom-aligned across all three columns inside stepped diagonal chamfer.
  Widget _buildLotB4Schematic(BuildContext context, SentryPalette p) {
    const double motoW = 86;
    const double motoH = 25;
    const double motoGap = 2.5;
    const double carW = 126;
    const double carH = 42;
    const double gapY = 3;
    const double boardW = 700;
    const double boardH = 516;
    const double bottomY = 482;

    final motoCol = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 9; i >= 1; i--) ...[
          if (i < 9) const SizedBox(height: motoGap),
          _bayTile(
            _findOrPlaceholder(
              spaceCode: 'B4-M$i',
              slotLabel: 'M$i',
              altSlotLabel: 'MB$i',
              compatibility: 'motorcycle_only',
            ),
            width: motoW,
            height: motoH,
            compactMoto: true,
          ),
        ],
      ],
    );

    final leftCol = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 8; i >= 1; i--) ...[
          if (i < 8) const SizedBox(height: gapY),
          _bayTile(
            _findOrPlaceholder(
              spaceCode: 'B4-L$i',
              slotLabel: 'L$i',
            ),
            width: carW,
            height: carH,
          ),
        ],
      ],
    );

    final rightCol = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 10; i >= 1; i--) ...[
          if (i < 10) const SizedBox(height: gapY),
          _bayTile(
            _findOrPlaceholder(
              spaceCode: 'B4-R$i',
              slotLabel: 'R$i',
            ),
            width: carW,
            height: carH,
          ),
        ],
      ],
    );

    return SizedBox(
      width: boardW,
      height: boardH,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _LotPerimeterPainter(
                color: p.muted.withValues(alpha: 0.28),
                polygon: const [
                  Offset(348, 22),
                  Offset(672, 22),
                  Offset(672, 502),
                  Offset(24, 502),
                  Offset(24, 218),
                  Offset(180, 218),
                  Offset(180, 120),
                ],
              ),
            ),
          ),
          Positioned(
            left: 68,
            top: bottomY - (9 * motoH + 8 * motoGap),
            child: motoCol,
          ),
          Positioned(
            left: 196,
            top: bottomY - (8 * carH + 7 * gapY),
            child: leftCol,
          ),
          Positioned(
            right: 48,
            top: bottomY - (10 * carH + 9 * gapY),
            child: rightCol,
          ),
        ],
      ),
    );
  }

  /// Schematic #5: Lot B5 — Overflow Lot (aggregate pooled capacity zone)
  Widget _buildLotB5OverflowGrid(BuildContext context, SentryPalette p) {
    if (!widget.lotMeta.hasIndividualSlots) {
      return SentryCard(
        key: const Key('lot_b5_overflow_aggregate_card'),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Callout(
              tone: PillTone.warn,
              icon: Icons.layers_outlined,
              title: 'Overflow lot — no individual slots',
              message:
                  'Lot B5 operates as a pooled Overflow Zone without individual numbered parking bays. Priority routing spills vehicles here when Lots B1–B4 reach capacity.',
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                StatusPill(
                  label: widget.awaitingTelemetry
                      ? 'Overflow Zone · Awaiting telemetry'
                      : 'Overflow Zone · Aggregate Capacity Active',
                  tone: widget.awaitingTelemetry
                      ? PillTone.neutral
                      : PillTone.warn,
                  icon: Icons.layers_outlined,
                ),
                const StatusPill(
                  label: 'No individual slots',
                  tone: PillTone.neutral,
                  icon: Icons.grid_off_outlined,
                ),
              ],
            ),
          ],
        ),
      );
    }
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final s in widget.lotSpaces)
          _bayTile(s, width: 168, height: 68),
      ],
    );
  }
}

class _BlueprintSlotTile extends StatefulWidget {
  final SpaceDto space;
  final double width;
  final double height;
  final bool selected;
  final bool awaitingTelemetry;
  final bool verticalBay;
  final bool compactMoto;
  final VoidCallback onTap;

  const _BlueprintSlotTile({
    required this.space,
    required this.width,
    required this.height,
    required this.selected,
    required this.awaitingTelemetry,
    this.verticalBay = false,
    this.compactMoto = false,
    required this.onTap,
  });

  @override
  State<_BlueprintSlotTile> createState() => _BlueprintSlotTileState();
}

class _BlueprintSlotTileState extends State<_BlueprintSlotTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final space = widget.space;
    final width = widget.width;
    final height = widget.height;
    final selected = widget.selected;
    final awaitingTelemetry = widget.awaitingTelemetry;
    final verticalBay = widget.verticalBay;
    final compactMoto = widget.compactMoto;
    final onTap = widget.onTap;
    final p = SentryPalette.of(context);
    final isMoto = space.compatibility == 'motorcycle_only';
    final isPwd = space.isAccessiblePwd;
    final isUnconfirmed = space.isUnconfirmed;

    Color bg = p.card.withValues(alpha: 0.55);
    Color borderColor = selected ? SentryColors.crimson : p.line;
    double borderWidth = selected ? 2.2 : 1.1;

    if (awaitingTelemetry) {
      bg = (isUnconfirmed ? p.subtle : p.card).withValues(alpha: 0.55);
      borderColor = p.line.withValues(alpha: 0.70);
    } else if (isUnconfirmed) {
      bg = p.subtle.withValues(alpha: 0.48);
      borderColor = p.muted.withValues(alpha: 0.35);
    } else if (space.hasOccupancyConflict) {
      bg = p.err.withValues(alpha: p.isDark ? 0.18 : 0.12);
      borderColor = selected ? p.text : p.err.withValues(alpha: 0.85);
      borderWidth = 1.8;
    } else if (space.isUnknownOrStale) {
      bg = p.subtle.withValues(alpha: 0.48);
      borderColor = p.muted.withValues(alpha: 0.35);
    } else if (space.allocationStatus == 'held') {
      bg = p.warn.withValues(alpha: p.isDark ? 0.16 : 0.11);
      borderColor = p.warn.withValues(alpha: 0.78);
      borderWidth = 1.3;
    } else if (space.isTrulyAvailableForAllocation) {
      bg = p.ok.withValues(alpha: p.isDark ? 0.12 : 0.08);
      borderColor = p.ok.withValues(alpha: p.isDark ? 0.62 : 0.52);
      borderWidth = 1.25;
    } else if (space.allocationStatus == 'assigned' ||
        space.physicalStatus == 'occupied') {
      bg = p.crimson.withValues(alpha: p.isDark ? 0.18 : 0.12);
      borderColor = p.crimson.withValues(alpha: p.isDark ? 0.75 : 0.65);
      borderWidth = 1.35;
    }

    if (isMoto && !selected) {
      borderColor = const Color(0xFF7C3AED).withValues(alpha: 0.65);
    } else if (isPwd && !selected) {
      borderColor = const Color(0xFF0284C7).withValues(alpha: 0.75);
      borderWidth = 1.6;
    }

    final statusShort = awaitingTelemetry
        ? 'Awaiting'
        : space.hasOccupancyConflict
            ? 'Conflict'
            : space.isUnknownOrStale
                ? 'Unknown'
                : space.allocationStatus == 'held'
                    ? 'Held (30s)'
                    : space.isTrulyAvailableForAllocation
                        ? 'Free'
                        : 'Occupied';

    final statusDotColor = awaitingTelemetry
        ? p.muted
        : space.hasOccupancyConflict
            ? p.err
            : space.isUnknownOrStale
                ? p.muted
                : space.allocationStatus == 'held'
                    ? p.warn
                    : space.isTrulyAvailableForAllocation
                        ? p.ok
                        : p.crimson;

    final Color statusTextColor;
    if (awaitingTelemetry || isUnconfirmed || space.isUnknownOrStale) {
      statusTextColor = p.text.withValues(alpha: 0.70);
    } else if (space.hasOccupancyConflict) {
      statusTextColor = p.errText;
    } else if (space.allocationStatus == 'held') {
      statusTextColor = p.warnText;
    } else if (space.isTrulyAvailableForAllocation) {
      statusTextColor = p.okText;
    } else {
      statusTextColor = p.errText;
    }

    const selectedRingColor = SentryColors.crimson;
    if (selected) {
      borderColor = selectedRingColor;
      borderWidth = 2.2;
    } else if (_hover && !awaitingTelemetry) {
      borderColor = SentryColors.crimsonHover;
      borderWidth = 1.9;
    }

    final core = AnimatedContainer(
      duration: SentryMotion.of(context, const Duration(milliseconds: 160)),
      curve: Curves.easeOutCubic,
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(compactMoto ? 6 : 8),
        border: Border.all(color: borderColor, width: borderWidth),
        boxShadow: selected
            ? [
                BoxShadow(
                  color: selectedRingColor.withValues(alpha: 0.20),
                  blurRadius: 10,
                  spreadRadius: 0.5,
                ),
              ]
            : (_hover && !awaitingTelemetry
                ? [
                    BoxShadow(
                      color: selectedRingColor.withValues(alpha: 0.14),
                      blurRadius: 8,
                      spreadRadius: 0.25,
                    ),
                  ]
                : null),
      ),
      clipBehavior: Clip.antiAlias,
      child: compactMoto
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      space.displaySlotLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SentryTheme.mono(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                      ).copyWith(height: 1.05),
                    ),
                  ),
                  const Icon(
                    Icons.two_wheeler_outlined,
                    size: 11,
                    color: Color(0xFF7C3AED),
                  ),
                  const SizedBox(width: 4),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: statusDotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
            )
          : Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 8,
                vertical: verticalBay ? 5 : 4,
              ),
              child: verticalBay
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            space.displaySlotLabel,
                            style: SentryTheme.mono(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: p.text,
                            ),
                          ),
                        ),
                        if (!awaitingTelemetry &&
                            space.physicalStatus == 'occupied')
                          Opacity(
                            opacity: 0.76,
                            child: RotatedBox(
                              quarterTurns: 1,
                              child: VehicleTopDownSvg(
                                vehicleType: 'car',
                                primaryColor: space.hasOccupancyConflict
                                    ? p.err
                                    : SentryColors.crimson,
                                width: 30,
                                height: 15,
                              ),
                            ),
                          )
                        else
                          Icon(
                            Icons.directions_car_outlined,
                            size: 15,
                            color: p.muted.withValues(alpha: 0.28),
                          ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6.5,
                              height: 6.5,
                              decoration: BoxDecoration(
                                color: statusDotColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                statusShort,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: statusTextColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Flexible(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  space.displaySlotLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: SentryTheme.mono(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: p.text,
                                  ).copyWith(height: 1.05),
                                ),
                              ),
                              const SizedBox(width: 4),
                              if (isPwd)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0284C7),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.accessible_rounded,
                                        size: 10.5,
                                        color: Colors.white,
                                      ),
                                      SizedBox(width: 2),
                                      Text(
                                        'PWD',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                          height: 1.05,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else if (isMoto)
                                const Icon(
                                  Icons.two_wheeler_outlined,
                                  size: 13,
                                  color: Color(0xFF7C3AED),
                                ),
                              const Spacer(),
                              if (!awaitingTelemetry &&
                                  space.physicalStatus == 'occupied')
                                Opacity(
                                  opacity: 0.76,
                                  child: VehicleTopDownSvg(
                                    vehicleType: isMoto ? 'motorcycle' : 'car',
                                    primaryColor: space.hasOccupancyConflict
                                        ? p.err
                                        : SentryColors.crimson,
                                    width: 26,
                                    height: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Flexible(
                          child: Row(
                            children: [
                              Container(
                                width: 6.5,
                                height: 6.5,
                                decoration: BoxDecoration(
                                  color: statusDotColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  statusShort,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: statusTextColor,
                                    height: 1.05,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
    );

    if (awaitingTelemetry) {
      return Tooltip(
        message: '${space.spaceCode} · Awaiting telemetry',
        child: core,
      );
    }

    return Tooltip(
      message:
          '${space.spaceCode} · $statusShort${space.assignedVehicleCode != null ? ' · ${space.assignedVehicleCode}' : ''}',
      waitDuration: const Duration(milliseconds: 450),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedScale(
          scale: _hover && !selected ? 1.04 : 1.0,
          duration:
              SentryMotion.of(context, const Duration(milliseconds: 140)),
          curve: Curves.easeOutCubic,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: Key('bay_card_${space.spaceCode}'),
              onTap: onTap,
              borderRadius: BorderRadius.circular(compactMoto ? 6 : 8),
              child: core,
            ),
          ),
        ),
      ),
    );
  }
}

class _LotPerimeterPainter extends CustomPainter {
  final List<Offset> polygon;
  final Color color;

  const _LotPerimeterPainter({
    required this.polygon,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (polygon.length < 3) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    final path = Path()..addPolygon(polygon, true);
    const dashLen = 7.0;
    const gapLen = 5.0;
    for (final metric in path.computeMetrics()) {
      double dist = 0;
      while (dist < metric.length) {
        final next = math.min(dist + dashLen, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist = next + gapLen;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LotPerimeterPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.polygon != polygon;
}
