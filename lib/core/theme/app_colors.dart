import 'package:flutter/material.dart';

/// Brand palette for NAMU.
///
/// Emerald communicates money/trust, warm gold adds a premium accent, and
/// soft parchment neutrals keep long ledger sessions easy on the eyes.
class AppColors {
  AppColors._();

  static const Color emerald = Color(0xFF0F7665);
  static const Color emeraldDeep = Color(0xFF064E42);
  static const Color emeraldSoft = Color(0xFFDCEFE8);
  static const Color gold = Color(0xFFD0A63A);
  static const Color goldSoft = Color(0xFFF8F0D6);
  static const Color ink = Color(0xFF14231F);
  static const Color inkMuted = Color(0xFF647973);
  static const Color background = Color(0xFFF6F8F5);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color line = Color(0xFFDCE7E2);

  static const Color darkBackground = Color(0xFF07110E);
  static const Color darkSurface = Color(0xFF101C19);
  static const Color darkSurfaceAlt = Color(0xFF172724);
  static const Color darkLine = Color(0xFF264038);
  static const Color darkInk = Color(0xFFEDF6F2);
  static const Color darkInkMuted = Color(0xFF9AB0A8);

  static const Color send = Color(0xFFD4644A);
  static const Color receive = Color(0xFF1C8C69);
  static const Color warning = Color(0xFFC7881F);
  static const Color danger = Color(0xFFB4463C);
  static const Color info = Color(0xFF3478B8);

  /// Status colours that remain legible in both themes.
  static Color positive(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF60D4A8)
      : const Color(0xFF12795E);

  static Color negative(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFF0957E)
      : const Color(0xFFB84F38);

  static Color muted(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? darkInkMuted
      : inkMuted;

  static Color card(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkSurface : surface;

  static Color lineColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkLine : line;

  static const LinearGradient heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF073F36), Color(0xFF0F7665), Color(0xFF15907C)],
    stops: [0.0, 0.55, 1.0],
  );

  static const LinearGradient goldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFE6CA6B), Color(0xFFC89D2D)],
  );

  static const LinearGradient surfaceGlow = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFF9FCFA), Color(0xFFF1F6F3)],
  );
}
