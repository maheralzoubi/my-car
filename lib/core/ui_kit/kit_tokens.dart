import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

/// Status / accent tone shared by chips, icon badges, lamps and progress
/// bars — the soft-tinted look of the MyCar presentation design.
enum KitTone {
  ok,
  cyan,
  warn,
  crit,
  orange,
  neutral;

  /// Foreground (text, icon, dot) color.
  Color get color => switch (this) {
    KitTone.ok => AppColors.statusOk,
    KitTone.cyan => AppColors.accentCyan,
    KitTone.warn => AppColors.statusWarning,
    // Pure #FF1744 is hard to read as small text on dark; the design uses a
    // lighter red for text and keeps #FF1744 for dots and bars.
    KitTone.crit => const Color(0xFFFF6A84),
    KitTone.orange => AppColors.accentOrange,
    KitTone.neutral => AppColors.textSecondary,
  };

  /// Solid color for dots, bars and rings (no lightening).
  Color get solid => this == KitTone.crit ? AppColors.statusCritical : color;

  /// Soft fill behind chips and icon badges.
  Color get soft => switch (this) {
    KitTone.ok => AppColors.statusOk.withValues(alpha: 0.14),
    KitTone.cyan => AppColors.accentCyan.withValues(alpha: 0.14),
    KitTone.warn => AppColors.statusWarning.withValues(alpha: 0.14),
    KitTone.crit => AppColors.statusCritical.withValues(alpha: 0.16),
    KitTone.orange => AppColors.accentOrange.withValues(alpha: 0.16),
    KitTone.neutral => const Color(0x12FFFFFF), // white 7%
  };
}

/// Screen backgrounds used by the design: solid near-black for data screens,
/// navy → black for "flow" screens (mode selection, connection, roadside).
abstract final class KitColors {
  KitColors._();

  static const Color screen = AppColors.backgroundDark; // #0D0D0D
  static const Color card = AppColors.surfaceDark; // #1C1B1F
  static const Color raised = AppColors.surfaceDarkElevated; // #2D2D30
  static const Color line = AppColors.border; // white 10%
  static const Color track = AppColors.surfaceDarkElevated;
  static const Color navBar = Color(0xFF151518);

  static const LinearGradient navy = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [AppColors.backgroundDarkBlue, AppColors.backgroundDark],
  );
}
