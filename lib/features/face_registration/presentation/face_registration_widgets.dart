import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/theme/sentry_colors.dart';
import '../../../core/theme/sentry_theme.dart';
import '../../../core/widgets/status_pills.dart';
import '../data/face_registration_models.dart';
import '../state/capture_logic.dart';

/// Overlay colours fixed by the mechanics handoff (§3A).
const Color kFaceBoxAccepted = Color(0xFF22C55E);
const Color kFaceBoxRejected = Color(0xFFF59E0B);
const Color kOtherFaceBox = Color(0xFF94A3B8);

/// Converts a Face Service box `[x, y, width, height]` (frame pixels) into a
/// rect in a widget of [canvas] size, scaled by `frame_size`.
Rect? faceBoxRect(List<double>? box, List<double>? frameSize, Size canvas) {
  if (box == null || box.length != 4) return null;
  if (frameSize == null || frameSize.length != 2) return null;
  final fw = frameSize[0], fh = frameSize[1];
  if (fw <= 0 || fh <= 0) return null;
  final sx = canvas.width / fw, sy = canvas.height / fh;
  return Rect.fromLTWH(box[0] * sx, box[1] * sy, box[2] * sx, box[3] * sy);
}

/// Draws `face_box` (solid green/amber) and `other_face_boxes` (dashed gray).
class FaceBoxOverlayPainter extends CustomPainter {
  final FaceFrameData? frame;

  FaceBoxOverlayPainter(this.frame);

  @override
  void paint(Canvas canvas, Size size) {
    final f = frame;
    if (f == null) return;
    final others = Paint()
      ..color = kOtherFaceBox
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final b in f.otherFaceBoxes) {
      final r = faceBoxRect(b, f.frameSize, size);
      if (r != null) _dashedRect(canvas, r, others);
    }
    final r = faceBoxRect(f.faceBox, f.frameSize, size);
    if (r != null) {
      canvas.drawRect(
        r,
        Paint()
          ..color = f.accepted ? kFaceBoxAccepted : kFaceBoxRejected
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  void _dashedRect(Canvas canvas, Rect r, Paint paint) {
    const dash = 8.0, gap = 6.0;
    void line(Offset a, Offset b) {
      final total = (b - a).distance;
      if (total <= 0) return;
      final dir = (b - a) / total;
      var d = 0.0;
      while (d < total) {
        final end = (d + dash).clamp(0.0, total);
        canvas.drawLine(a + dir * d, a + dir * end, paint);
        d += dash + gap;
      }
    }

    line(r.topLeft, r.topRight);
    line(r.topRight, r.bottomRight);
    line(r.bottomRight, r.bottomLeft);
    line(r.bottomLeft, r.topLeft);
  }

  @override
  bool shouldRepaint(FaceBoxOverlayPainter old) => !identical(old.frame, frame);
}

/// 4-step progress header.
class FaceWizardStepper extends StatelessWidget {
  final int current; // 0..3, 4 = complete
  const FaceWizardStepper({super.key, required this.current});

  static const _labels = [
    'Camera & consent',
    'Multi-angle capture',
    'Consistency check',
    'Verify & save',
  ];

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < _labels.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: i == current
                  ? p.crimsonTint
                  : (i < current ? p.okTint : p.subtle),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: i == current ? p.crimson : p.line,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  i < current
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 15,
                  color: i < current
                      ? p.ok
                      : (i == current ? p.crimson : p.muted),
                ),
                const SizedBox(width: 6),
                Text(
                  'Step ${i + 1} · ${_labels[i]}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: i == current ? FontWeight.w700 : FontWeight.w500,
                    color: p.text,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The 7 angle chips: `count / 5+`, green `✓ count` once complete.
class PoseBinChips extends StatelessWidget {
  final CaptureProgress progress;
  const PoseBinChips({super.key, required this.progress});

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final bin in progress.targets.bins)
          Builder(builder: (context) {
            final done = progress.isBinComplete(bin);
            return Container(
              key: Key('pose_chip_$bin'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: done ? p.okTint : p.subtle,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: done ? p.ok : p.line),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    poseBinLabel(bin),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    progress.chipCaption(bin),
                    style: SentryTheme.mono(
                      fontSize: 12,
                      color: done ? p.okText : p.muted,
                    ),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}

/// Colour-coded lighting pill (§3B).
class LightingPill extends StatelessWidget {
  final FaceLighting? lighting;
  const LightingPill({super.key, required this.lighting});

  @override
  Widget build(BuildContext context) {
    final l = lighting;
    if (l == null) {
      return const StatusPill(
        label: 'Lighting: waiting for frames',
        tone: PillTone.neutral,
        icon: Icons.wb_sunny_outlined,
      );
    }
    final (tone, icon) = switch (l.status) {
      'good' => (PillTone.ok, Icons.wb_sunny_rounded),
      'low_light' => (PillTone.warn, Icons.wb_twilight_rounded),
      'too_dark' || 'too_bright' => (PillTone.err, Icons.warning_amber_rounded),
      _ => (PillTone.neutral, Icons.wb_sunny_outlined),
    };
    return StatusPill(
      label: l.message ?? 'Lighting: ${l.status.replaceAll('_', ' ')}',
      tone: tone,
      icon: icon,
    );
  }
}

/// Collapsed "Technical Details" drawer: live pose + raw response JSON.
/// Responses never contain image data, so nothing biometric is shown here.
class TechnicalDetailsDrawer extends StatelessWidget {
  final String? registrationId;
  final FaceFrameData? frame;
  final Map<String, dynamic>? rawResponse;

  const TechnicalDetailsDrawer({
    super.key,
    this.registrationId,
    this.frame,
    this.rawResponse,
  });

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    String fmt(double? v) => v == null ? '—' : v.toStringAsFixed(3);
    final raw = rawResponse == null
        ? '—'
        : const JsonEncoder.withIndent('  ').convert(rawResponse);
    final mono = SentryTheme.mono(fontSize: 12, color: p.slate);
    return Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        key: const Key('face_reg_technical_details'),
        initiallyExpanded: false,
        tilePadding: EdgeInsets.zero,
        title: const Text('Technical Details'),
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('registration_id: ${registrationId ?? '—'}', style: mono),
          Text('pose_bin: ${frame?.poseBin ?? '—'}', style: mono),
          Text('live_pose.yaw: ${fmt(frame?.liveYaw)}   '
              'live_pose.pitch: ${fmt(frame?.livePitch)}', style: mono),
          Text('Thresholds — yaw: slight ≥ 0.12, far ≥ 0.24 · '
              'pitch: up ≤ 0.51, down ≥ 0.61', style: mono),
          const SizedBox(height: 8),
          Container(
            constraints: const BoxConstraints(maxHeight: 260),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.subtle,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.line),
            ),
            child: SingleChildScrollView(
              child: SelectableText(raw, style: mono),
            ),
          ),
        ],
      ),
    );
  }
}
