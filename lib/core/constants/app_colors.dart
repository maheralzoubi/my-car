import 'package:flutter/material.dart';

/// Application color tokens.
///
/// The app is dark-only. Prefer the tokens in the first sections (brand,
/// backgrounds, text, borders, status) for all new UI. The legacy Material
/// baseline colors at the bottom are kept only so existing call sites compile
/// and will be migrated away.
abstract final class AppColors {
  AppColors._();

  // ── Brand: Miqdam Car ────────────────────────────────────────────────────
  // Violet ink with a desert-sand counter-accent. Source of truth for the
  // logo and launcher icons too (branding/, see branding/README.md).

  /// Primary accent: actions, links, active states, live data.
  static const Color brandPrimary = Color(0xFF9B8CFF);

  /// Deeper violet for gradients and fills behind white (logo tile, icon).
  static const Color brandPrimaryDeep = Color(0xFF4A35D1);

  /// Secondary accent: highlights, badges, secondary CTAs.
  static const Color brandSecondary = Color(0xFFF4C58A);

  /// Legacy name of [brandPrimary]; existing screens still use it.
  static const Color accentCyan = brandPrimary;

  /// Legacy name of [brandSecondary]; existing screens still use it.
  static const Color accentOrange = brandSecondary;

  // ── Backgrounds & surfaces (darkest → lightest) ─────────────────────────
  /// Default scaffold background: ink with a violet undertone.
  static const Color backgroundDark = Color(0xFF0C0B12);

  /// Deep indigo for the top of "flow" screen gradients (splash, connection).
  static const Color backgroundDeep = Color(0xFF1B1640);

  /// Cards, sheets, dialogs.
  static const Color surfaceDark = Color(0xFF17151F);

  /// Raised elements on top of a surface (menus, snackbars, selected rows).
  static const Color surfaceDarkElevated = Color(0xFF25222F);

  /// Translucent fill for glass-style cards on any background.
  static const Color surfaceGlass = Color(0x0DFFFFFF); // white @ 5%

  // ── Text ─────────────────────────────────────────────────────────────────
  /// Primary text and icons.
  static const Color textLight = Color(0xFFECEAF4);

  /// Secondary text: labels, captions, metadata.
  static const Color textSecondary = Color(0xFFA39FB5);

  /// Disabled text and placeholders.
  static const Color textMuted = Color(0xFF67637A);

  /// Text/icons placed on a brand-primary or brand-secondary fill.
  static const Color onAccent = Color(0xFF0C0B12);

  // ── Borders & dividers ───────────────────────────────────────────────────
  /// Card outlines, input borders, dividers.
  static const Color border = Color(0x1AFFFFFF); // white @ 10%

  /// Very subtle separators inside cards.
  static const Color borderSubtle = Color(0x0DFFFFFF); // white @ 5%

  // ── Status (vehicle health, alerts, DTC severity) ───────────────────────
  static const Color statusOk = Color(0xFF00E676);
  static const Color statusWarning = Color(0xFFFFD600);
  static const Color statusCritical = Color(0xFFFF1744);

  // ── Utility ──────────────────────────────────────────────────────────────
  static const Color white = Color(0xFFFFFFFF);
  static const Color transparent = Color(0x00000000);

  // ── Legacy (Material baseline palette) ───────────────────────────────────
  // Not part of the app's visual language. Kept so existing screens compile;
  // migrate call sites to the tokens above.

  @Deprecated('Use brandPrimary')
  static const Color primary = Color(0xFF6750A4);
  @Deprecated('Use brandPrimary')
  static const Color primaryLight = Color(0xFFE8DEF8);
  @Deprecated('Use brandPrimary')
  static const Color primaryDark = Color(0xFF4F378B);
  @Deprecated('Use brandSecondary')
  static const Color secondary = Color(0xFF625B71);
  @Deprecated('Use surfaceDarkElevated')
  static const Color secondaryLight = Color(0xFFE7E0EC);
  @Deprecated('Use surfaceDarkElevated')
  static const Color secondaryDark = Color(0xFF49454F);
  @Deprecated('Use surfaceDark')
  static const Color surface = Color(0xFFFFFBFE);
  @Deprecated('Use surfaceDarkElevated')
  static const Color surfaceVariant = Color(0xFFE7E0EC);
  @Deprecated('Use backgroundDark')
  static const Color background = Color(0xFFFFFBFE);
  @Deprecated('Use statusCritical')
  static const Color error = Color(0xFFB3261E);
  @Deprecated('Use statusCritical with alpha')
  static const Color errorContainer = Color(0xFFF9DEDC);
  @Deprecated('Use statusCritical')
  static const Color errorLight = Color(0xFFF2B8B5);
  @Deprecated('Use statusCritical')
  static const Color errorDark = Color(0xFF601410);
  @Deprecated('Use statusOk')
  static const Color success = Color(0xFF2E7D32);
  @Deprecated('Use statusOk with alpha')
  static const Color successContainer = Color(0xFFC8E6C9);
  @Deprecated('Use onAccent')
  static const Color onPrimary = Color(0xFFFFFFFF);
  @Deprecated('Use onAccent')
  static const Color onSecondary = Color(0xFFFFFFFF);
  @Deprecated('Use textLight')
  static const Color onSurface = Color(0xFF1C1B1F);
  @Deprecated('Use textSecondary')
  static const Color onSurfaceVariant = Color(0xFF49454F);
  @Deprecated('Use white')
  static const Color onError = Color(0xFFFFFFFF);
  @Deprecated('Use textSecondary or border')
  static const Color outline = Color(0xFF79747E);
  @Deprecated('Use border')
  static const Color outlineVariant = Color(0xFFCAC4D0);
  @Deprecated('Use backgroundDark')
  static const Color grayDark = Color(0xFF0D0D0D);
  @Deprecated('Use surfaceDark')
  static const Color grayMid = Color(0xFF1A1A1A);
  @Deprecated('Use surfaceDarkElevated')
  static const Color grayDarker = Color(0xFF2D2D2D);
}
