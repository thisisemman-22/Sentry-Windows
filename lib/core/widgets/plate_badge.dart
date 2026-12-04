import 'package:flutter/material.dart';
import '../theme/sentry_colors.dart';
import '../theme/sentry_theme.dart';

/// License Plate Badge Widget (`PlateBadge`) matching §4.2:
/// - `height: 26px`, `padding: EdgeInsets.symmetric(horizontal: 9)`
/// - `borderRadius: BorderRadius.circular(6)`
/// - background `--subtle`, `1px solid --line`, bold uppercase monospace text with `letterSpacing: 0.8`.
class PlateBadge extends StatelessWidget {
  final String? plateText;
  final String? rfidUid;
  final bool isCompact;
  final double? fixedWidth;

  const PlateBadge({
    super.key,
    this.plateText,
    this.rfidUid,
    this.isCompact = false,
    this.fixedWidth,
  });

  /// Canonical display text rendered inside a [PlateBadge].
  static String formatDisplay({String? plateText, String? rfidUid}) {
    if (plateText != null && plateText.trim().isNotEmpty) {
      return plateText.toUpperCase();
    }
    return rfidUid != null ? 'RFID:$rfidUid' : 'UNREADABLE';
  }

  /// Measures a tight uniform width sized to the longest rendered badge on the
  /// current visible page so columns align without padded excess whitespace.
  static double measureUniformWidth(
    BuildContext context,
    Iterable<({String? plateText, String? rfidUid})> items, {
    bool isCompact = false,
    double maxWidth = 220,
  }) {
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection =
        Directionality.maybeOf(context) ?? TextDirection.ltr;
    final style = SentryTheme.mono(
      fontSize: isCompact ? 11 : 12,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.8,
    ).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    var widestText = 0.0;
    var hasAny = false;
    for (final item in items) {
      hasAny = true;
      final display = formatDisplay(
        plateText: item.plateText,
        rfidUid: item.rfidUid,
      );
      final painter = TextPainter(
        text: TextSpan(text: display, style: style),
        maxLines: 1,
        textDirection: textDirection,
        textScaler: textScaler,
      )..layout();
      if (painter.width > widestText) {
        widestText = painter.width;
      }
      painter.dispose();
    }
    if (!hasAny) {
      return 0;
    }
    final chromeWidth =
        2.0 + (isCompact ? 14.0 : 18.0) + 12.0 + 5.0 + 2.0;
    return (widestText + chromeWidth).ceilToDouble().clamp(0.0, maxWidth);
  }

  @override
  Widget build(BuildContext context) {
    final p = SentryPalette.of(context);
    final isRfidOnly =
        (plateText == null || plateText!.trim().isEmpty) && rfidUid != null;
    final display = formatDisplay(plateText: plateText, rfidUid: rfidUid);

    final isUnreadable = display == 'UNREADABLE';

    return Container(
      width: fixedWidth,
      height: isCompact ? 23 : 26,
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 7 : 9),
      decoration: BoxDecoration(
        color: isUnreadable
            ? p.errTint
            : isRfidOnly
                ? p.infoTint
                : p.subtle,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isUnreadable
              ? p.err.withValues(alpha: 0.45)
              : isRfidOnly
                  ? p.info.withValues(alpha: 0.45)
                  : p.line,
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: fixedWidth == null ? MainAxisSize.min : MainAxisSize.max,
        mainAxisAlignment: fixedWidth == null
            ? MainAxisAlignment.start
            : MainAxisAlignment.center,
        children: [
          Icon(
            isRfidOnly
                ? Icons.contactless_outlined
                : Icons.directions_car_filled_outlined,
            size: 12,
            color: isUnreadable
                ? p.errText
                : isRfidOnly
                    ? p.info
                    : p.crimson,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              display,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: SentryTheme.mono(
                fontSize: isCompact ? 11 : 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: isUnreadable ? p.errText : p.text,
              ).copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
