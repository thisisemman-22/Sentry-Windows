import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Plan coordinates follow the orientation of the annotated Alangilan aerial.
const planCenters = <String, Offset>{
  'B1': Offset(349, 185),
  'B2': Offset(370, 328),
  'B3': Offset(520, 414),
  'B4': Offset(534, 510),
  'B5': Offset(544, 582),
};

const planNames = {
  'B1': 'CET',
  'B2': 'STEER Hub',
  'B3': 'Sparta Gym',
  'B4': 'Albert Einstein',
  'B5': 'Overflow',
};

class CampusPlanTransform {
  final double scale;
  final Offset origin;
  CampusPlanTransform(Size size)
      : scale = math.min(size.width / 690, size.height / 548),
        origin = size.center(Offset.zero);
  Offset project(Offset world) =>
      origin + (world - const Offset(457, 345)) * scale;
}

class CampusAerialPainter extends CustomPainter {
  final bool dark;
  const CampusAerialPainter({required this.dark});

  @override
  void paint(Canvas c, Size size) {
    final t = CampusPlanTransform(size);
    final field = dark ? const Color(0xff182a2b) : const Color(0xffe5eadf);
    final roof = dark ? const Color(0xff976d65) : const Color(0xffc58e7f);
    final annex = dark ? const Color(0xff697d7a) : const Color(0xffb3beb2);
    final pavement = dark ? const Color(0xff405151) : const Color(0xffe1ddd0);
    final lane = dark ? const Color(0xff5e6a65) : const Color(0xfff8f5ea);
    c.drawColor(field, BlendMode.src);
    c.translate(t.origin.dx, t.origin.dy);
    c.scale(t.scale);
    c.translate(-457, -345);
    Path outline(List<Offset> points) => Path()..addPolygon(points, true);
    void road(List<Offset> points, double width) {
      final path = Path()..addPolygon(points, false);
      for (final edge in [true, false]) {
        c.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeJoin = StrokeJoin.round
              ..color = edge ? pavement : lane
              ..strokeWidth = width + (edge ? 4 : 0));
      }
    }

    void building(List<Offset> corners, Color tint) {
      final path = outline(corners);
      final bounds = path.getBounds();
      c.drawPath(path.shift(const Offset(3, 5)),
          Paint()..color = Colors.black.withValues(alpha: .12));
      c.drawPath(path, Paint()..color = tint);
      c.save();
      c.clipPath(path);
      for (double x = bounds.left - 30; x < bounds.right + 32; x += 6) {
        c.drawLine(
            Offset(x, bounds.top),
            Offset(x + 11, bounds.bottom),
            Paint()
              ..color = Colors.black.withValues(alpha: .055)
              ..strokeWidth = 1);
      }
      final ridge = Path()
        ..moveTo(bounds.left, bounds.center.dy)
        ..lineTo(bounds.right, bounds.center.dy - 4)
        ..lineTo(bounds.right, bounds.bottom)
        ..lineTo(bounds.left, bounds.bottom)
        ..close();
      c.drawPath(ridge, Paint()..color = Colors.black.withValues(alpha: .075));
      c.restore();
      c.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = tint.withValues(alpha: .9));
    }

    List<Offset> points(List<double> coords) => [
          for (int i = 0; i < coords.length; i += 2)
            Offset(coords[i], coords[i + 1])
        ];
    final forest = dark ? const Color(0xff31534b) : const Color(0xffadc4a6);
    void grove(double x, double y, int count, double sx, double sy, int seed) {
      final rng = math.Random(seed);
      for (var i = 0; i < count; i++) {
        final pt = Offset(x + rng.nextDouble() * sx, y + rng.nextDouble() * sy);
        final r = 4 + rng.nextDouble() * 8;
        c.drawCircle(pt + const Offset(1.5, 2), r,
            Paint()..color = Colors.black.withValues(alpha: .08));
        c.drawCircle(
            pt,
            r,
            Paint()
              ..color = Color.lerp(forest, field, rng.nextDouble() * .48)!);
      }
    }

    // Main approach, service roads and the eastern road bordering CEAFA.
    road(points([-520, 140, 202, 108, 445, 84, 690, 69, 1320, 48]), 20);
    road(points([214, 112, 225, 267, 246, 357, 259, 480, 280, 617]), 13);
    road(points([455, 84, 455, 262, 465, 378, 472, 477, 507, 572, 623, 621]),
        13);
    road(points([703, -220, 688, 120, 688, 258, 716, 387, 755, 609, 786, 910]),
        18);
    road(points([-450, 359, 229, 292, 456, 266, 685, 252, 1140, 195]), 13);
    road(points([198, 510, 365, 493, 467, 477, 568, 459]), 10);
    road(points([725, 543, 860, 525, 1340, 471]), 13);
    grove(105, 111, 80, 142, 143, 2);
    grove(260, 239, 49, 177, 36, 3);
    grove(510, 91, 64, 160, 66, 4);
    grove(695, 300, 112, 110, 239, 5);
    grove(86, 487, 70, 253, 70, 6);
    grove(468, 475, 18, 40, 63, 7);
    // The L-shaped CET building, gym roof and CEAFA wings follow the reference.
    building(
        points([274, 117, 398, 106, 405, 140, 319, 151, 329, 247, 293, 252]),
        roof);
    building(points([330, 157, 383, 152, 389, 225, 338, 232]), annex);
    building(points([409, 111, 440, 109, 447, 243, 420, 246]), annex);
    building(points([264, 309, 361, 300, 369, 359, 271, 367]), roof);
    building(points([283, 376, 446, 358, 458, 468, 297, 483]), roof);
    building(points([368, 488, 398, 485, 406, 580, 377, 583]), roof);
    building(
        points([550, 365, 711, 348, 720, 385, 583, 402, 588, 458, 560, 461]),
        roof);
    building(
        points([555, 461, 690, 447, 696, 475, 586, 492, 589, 509, 560, 511]),
        roof);
    building(points([561, 505, 711, 491, 719, 527, 569, 545]), roof);
    building(points([672, 379, 703, 375, 718, 493, 684, 496]), roof);
    building(points([469, 124, 533, 119, 543, 201, 473, 208]), annex);
    building(points([564, 107, 632, 100, 636, 150, 570, 158]), annex);
    building(points([488, 248, 554, 242, 562, 280, 493, 289]), annex);
    building(points([588, 191, 641, 184, 653, 243, 597, 248]), annex);
    for (final group in [
      (66.0, 170.0),
      (772.0, 192.0),
      (819.0, 412.0),
      (580.0, 14.0)
    ]) {
      for (var i = 0; i < 5; i++) {
        final x = group.$1 + i * 32.0, y = group.$2 - i * 3;
        building(points([x, y, x + 25, y - 3, x + 30, y + 33, x + 4, y + 37]),
            annex);
      }
    }
    // Light dotted paper texture is fixed to the plan at any window size.
    final dot = Paint()
      ..color = (dark ? Colors.white : Colors.black).withValues(alpha: .065);
    final visible = Rect.fromCenter(
        center: const Offset(457, 345),
        width: size.width / t.scale,
        height: size.height / t.scale);
    for (double x = (visible.left / 10).floor() * 10;
        x < visible.right;
        x += 10) {
      for (double y = (visible.top / 10).floor() * 10;
          y < visible.bottom;
          y += 10) {
        c.drawCircle(Offset(x, y), .55, dot);
      }
    }
  }

  @override
  bool shouldRepaint(CampusAerialPainter old) => old.dark != dark;
}
