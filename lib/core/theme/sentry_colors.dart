import 'package:flutter/material.dart';

/// Exact SENTRY Design System color tokens extracted from Team 5's mockup (`style.css`).
/// Supports both Light Mode and Pure OLED Dark Command Center Mode.
class SentryColors {
  SentryColors._();

  // Primary BatStateU Crimson Brand Tokens
  static const Color crimson = Color(0xFFC8102E);
  static const Color crimsonHover = Color(0xFFA60D26);
  static const Color crimsonDeep = Color(0xFF7F0A1D);
  static const Color crimsonDarkAccent = Color(0xFFF87171);
  static const Color crimsonSoftLight = Color(0xFFFDF2F4);
  static const Color crimsonPinkBadge = Color(0xFFFAE5E8);
  static const Color crimsonSoftDark = Color(0xFF280D12);

  // Light Mode Architectural Warm Limestone Surfaces & Ink
  static const Color lightBg = Color(0xFFF6F5F3);
  static const Color lightStageBg = Color(0xFFECEAE6);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightSubtle = Color(0xFFF0EEEB);
  static const Color lightLotGround = Color(0xFFE7E5E0);
  static const Color lightLine = Color(0xFFE2DFDA);
  static const Color lightText = Color(0xFF141312);
  static const Color lightSlate = Color(0xFF44403C);
  static const Color lightMuted = Color(0xFF6B6560);

  // Dark Mode (OLED Charcoal Command Center) Surfaces & Ink
  static const Color darkBg = Color(0xFF0A0A0C);
  static const Color darkCard = Color(0xFF131316);
  static const Color darkSubtle = Color(0xFF1A1A1F);
  static const Color darkLotGround = Color(0xFF0E0E12);
  static const Color darkLine = Color(0xFF27272E);
  static const Color darkText = Color(0xFFFAFAFA);
  static const Color darkSlate = Color(0xFFD4D4D8);
  static const Color darkMuted = Color(0xFFA1A1AA);

  // Semantic Status: Available / Allowed / Online (OK — restrained emerald)
  static const Color okLight = Color(0xFF15803D);
  static const Color okTextLight = Color(0xFF166534);
  static const Color okTintLight = Color(0xFFECFDF3);
  static const Color okDark = Color(0xFF22C55E);
  static const Color okTextDark = Color(0xFF4ADE80);
  static const Color okTintDark = Color(0x1F22C55E);

  // Semantic Status: Held / Review Required / Degraded (Warning)
  static const Color warnLight = Color(0xFFB45309);
  static const Color warnTextLight = Color(0xFF92400E);
  static const Color warnTintLight = Color(0xFFFFFBEB);
  static const Color warnDark = Color(0xFFF59E0B);
  static const Color warnTextDark = Color(0xFFFBBF24);
  static const Color warnTintDark = Color(0x22F59E0B);

  // Semantic Status: Denied / Conflict / Offline (Error — BatStateU Crimson)
  static const Color errLight = Color(0xFFC8102E);
  static const Color errTextLight = Color(0xFF9F1239);
  static const Color errTintLight = Color(0xFFFDF2F4);
  static const Color errDark = Color(0xFFFB7185);
  static const Color errTextDark = Color(0xFFFDA4AF);
  static const Color errTintDark = Color(0x24F43F5E);

  // Semantic Status: Telemetry / Info
  static const Color infoLight = Color(0xFF1D4ED8);
  static const Color infoTintLight = Color(0xFFEFF6FF);
  static const Color infoDark = Color(0xFF60A5FA);
  static const Color infoTintDark = Color(0x2060A5FA);
}

/// Theme-aware palette helper so widgets can resolve Light vs. OLED Dark tokens cleanly.
class SentryPalette {
  final bool isDark;

  const SentryPalette({required this.isDark});

  factory SentryPalette.of(BuildContext context) {
    return SentryPalette(
      isDark: Theme.of(context).brightness == Brightness.dark,
    );
  }

  Color get crimson => SentryColors.crimson;
  Color get crimsonHover =>
      isDark ? SentryColors.crimsonDarkAccent : SentryColors.crimsonHover;
  Color get crimsonTint =>
      isDark ? SentryColors.crimsonSoftDark : SentryColors.crimsonSoftLight;
  Color get bg => isDark ? SentryColors.darkBg : SentryColors.lightBg;
  Color get card => isDark ? SentryColors.darkCard : SentryColors.lightCard;
  Color get subtle =>
      isDark ? SentryColors.darkSubtle : SentryColors.lightSubtle;
  Color get lotGround =>
      isDark ? SentryColors.darkLotGround : SentryColors.lightLotGround;
  Color get line => isDark ? SentryColors.darkLine : SentryColors.lightLine;
  Color get text => isDark ? SentryColors.darkText : SentryColors.lightText;
  Color get slate => isDark ? SentryColors.darkSlate : SentryColors.lightSlate;
  Color get muted => isDark ? SentryColors.darkMuted : SentryColors.lightMuted;

  Color get ok => isDark ? SentryColors.okDark : SentryColors.okLight;
  Color get okText =>
      isDark ? SentryColors.okTextDark : SentryColors.okTextLight;
  Color get okTint =>
      isDark ? SentryColors.okTintDark : SentryColors.okTintLight;

  Color get warn => isDark ? SentryColors.warnDark : SentryColors.warnLight;
  Color get warnText =>
      isDark ? SentryColors.warnTextDark : SentryColors.warnTextLight;
  Color get warnTint =>
      isDark ? SentryColors.warnTintDark : SentryColors.warnTintLight;

  Color get err => isDark ? SentryColors.errDark : SentryColors.errLight;
  Color get errText =>
      isDark ? SentryColors.errTextDark : SentryColors.errTextLight;
  Color get errTint =>
      isDark ? SentryColors.errTintDark : SentryColors.errTintLight;

  Color get info => isDark ? SentryColors.infoDark : SentryColors.infoLight;
  Color get infoTint =>
      isDark ? SentryColors.infoTintDark : SentryColors.infoTintLight;

  /// Soft resting card shadow (mockup: `0 16px 36px -16px rgba(15,23,42,.28)`).
  List<BoxShadow> get shadowSoft => isDark
      ? const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 24,
            offset: Offset(0, 8),
            spreadRadius: -8,
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x1A0F172A),
            blurRadius: 30,
            offset: Offset(0, 14),
            spreadRadius: -14,
          ),
        ];

  /// Raised shadow for hovered / focused cards.
  List<BoxShadow> get shadowRaised => isDark
      ? const [
          BoxShadow(
            color: Color(0x99000000),
            blurRadius: 36,
            offset: Offset(0, 16),
            spreadRadius: -10,
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x330F172A),
            blurRadius: 40,
            offset: Offset(0, 20),
            spreadRadius: -16,
          ),
        ];

  /// Card border: mockup removes borders in dark mode and relies on depth.
  Color get cardBorder => isDark ? const Color(0x00000000) : line;
}
