import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../constants/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'kit_tokens.dart';

/// Screen background: solid near-black, or the navy → black gradient used
/// on flow screens (mode selection, connection, roadside).
class KitBackground extends StatelessWidget {
  const KitBackground({super.key, required this.child, this.navy = false});

  final Widget child;
  final bool navy;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: navy ? null : KitColors.screen,
      gradient: navy ? KitColors.navy : null,
    ),
    child: child,
  );
}

/// The design's ".box": a #1C1B1F card with a hairline border and 20px
/// corners. [accent] draws a colored border (e.g. a selected device or the
/// odometer card); [onTap] adds a ripple.
class KitCard extends StatelessWidget {
  const KitCard({
    super.key,
    required this.child,
    this.padding,
    this.accent,
    this.onTap,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? accent;
  final VoidCallback? onTap;

  /// Fill override (defaults to the card color).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20.r);
    Widget content = Padding(
      padding: padding ?? EdgeInsets.all(16.r),
      child: child,
    );
    if (onTap != null) {
      content = InkWell(onTap: onTap, borderRadius: radius, child: content);
    }
    return Material(
      color: color ?? KitColors.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: accent?.withValues(alpha: 0.45) ?? KitColors.line,
        ),
      ),
      child: content,
    );
  }
}

/// Soft pill: "متصل", "حرج", "3 أكواد", "مؤكدة"…
class KitChip extends StatelessWidget {
  const KitChip(
    this.label, {
    super.key,
    this.tone = KitTone.neutral,
    this.icon,
    this.textDirection,
  });

  final String label;
  final KitTone tone;
  final IconData? icon;

  /// Force a direction for Latin / numeric labels ("OBD 2", "24/7", codes)
  /// so they don't flip inside Arabic text. Null = inherit.
  final TextDirection? textDirection;

  @override
  Widget build(BuildContext context) {
    final chip = _build();
    return textDirection == null
        ? chip
        : Directionality(textDirection: textDirection!, child: chip);
  }

  Widget _build() {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: tone.soft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14.r, color: tone.color),
            SizedBox(width: 4.w),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.label.copyWith(
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
                color: tone.color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The design's ".ic" / ".d": a rounded square holding a tinted icon.
class KitIconBadge extends StatelessWidget {
  const KitIconBadge(
    this.icon, {
    super.key,
    this.tone = KitTone.cyan,
    this.size = 40,
    this.bordered = false,
  });

  final IconData icon;
  final KitTone tone;
  final double size;

  /// Adds the soft colored outline used on feature lists.
  final bool bordered;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size.r,
        height: size.r,
        decoration: BoxDecoration(
          color: tone == KitTone.neutral ? const Color(0x0FFFFFFF) : tone.soft,
          borderRadius: BorderRadius.circular((size * 0.3).r),
          border: bordered
              ? Border.all(color: tone.solid.withValues(alpha: 0.3))
              : null,
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: (size * 0.52).r, color: tone.color),
      ),
    );
  }
}

/// Screen / card title row: bold title with an optional chip or link on the
/// other side (the design's ".s-h").
class KitHeader extends StatelessWidget {
  const KitHeader(this.title, {super.key, this.trailing, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.headline.copyWith(fontSize: 22.sp),
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: AppTextStyles.label.copyWith(
                    fontWeight: FontWeight.w400,
                    color: AppColors.textSecondary,
                  ),
                ),
            ],
          ),
        ),
        if (trailing != null) ...[SizedBox(width: 8.w), trailing!],
      ],
    );
  }
}

/// Small grey caption at the top of a card (the design's ".t").
class KitCaption extends StatelessWidget {
  const KitCaption(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: AppTextStyles.label.copyWith(
      fontWeight: FontWeight.w400,
      color: AppColors.textSecondary,
    ),
  );
}

/// A card with a caption and a big number + unit, e.g. "سائل التبريد  91 °C".
/// Numbers and units always read left-to-right, also in Arabic.
class KitMetric extends StatelessWidget {
  const KitMetric({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.valueColor,
    this.compact = false,
    this.onTap,
  });

  final String label;
  final String value;
  final String? unit;
  final Color? valueColor;

  /// Smaller number for three-per-row layouts.
  final bool compact;
  final VoidCallback? onTap;

  static final _arabic = RegExp(r'[\u0600-\u06FF]');

  @override
  Widget build(BuildContext context) {
    final wordUnit = unit != null && _arabic.hasMatch(unit!);
    return KitCard(
      onTap: onTap,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 12.w : 16.w,
        vertical: 14.h,
      ),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            KitCaption(label),
            SizedBox(height: 6.h),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text.rich(
                TextSpan(
                  // LTR isolate keeps "-5" / "1,234.5" intact in RTL text.
                  text: wordUnit ? '\u2066$value\u2069' : value,
                  style: AppTextStyles.headline.copyWith(
                    fontSize: (compact ? 21 : 26).sp,
                    color: valueColor ?? AppColors.textLight,
                  ),
                  children: [
                    if (unit != null)
                      TextSpan(
                        text: ' $unit',
                        style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                      ),
                  ],
                ),
                // Symbol units (°C, km/h, %) read LTR; Arabic word units
                // ("كم", "كم/س") follow the number right-to-left.
                textDirection: wordUnit ? TextDirection.rtl : TextDirection.ltr,
                maxLines: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Health score ring (0–100) with the number in the middle.
class KitHealthRing extends StatelessWidget {
  const KitHealthRing({
    super.key,
    required this.score,
    required this.color,
    this.size = 112,
    this.stroke = 11,
  });

  final int score;
  final Color color;
  final double size;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size.r,
      child: CustomPaint(
        painter: _RingPainter(
          fraction: (score.clamp(0, 100)) / 100,
          color: color,
          stroke: stroke.r,
        ),
        child: Center(
          child: Text(
            '$score',
            style: AppTextStyles.display.copyWith(fontSize: (size * 0.3).sp),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.color,
    required this.stroke,
  });

  final double fraction;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    final track = Paint()
      ..color = KitColors.track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawOval(r, track);
    canvas.drawArc(r, -math.pi / 2, 2 * math.pi * fraction, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.color != color || old.stroke != stroke;
}

/// Semicircle gauge (the design's RPM / speed dials). [value] / [max] fills
/// the arc; [display] is the text shown (defaults to the rounded value).
class KitArcGauge extends StatelessWidget {
  const KitArcGauge({
    super.key,
    required this.value,
    required this.max,
    required this.color,
    required this.label,
    this.display,
    this.width = 140,
  });

  final double value;
  final double max;
  final Color color;
  final String label;
  final String? display;
  final double width;

  @override
  Widget build(BuildContext context) {
    final w = width.r;
    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: w,
            height: w * 0.62,
            child: CustomPaint(
              painter: _ArcPainter(
                fraction: max <= 0 ? 0 : (value / max).clamp(0.0, 1.0),
                color: color,
                stroke: w * 0.075,
              ),
              child: Align(
                alignment: const Alignment(0, 0.75),
                child: Text(
                  display ?? value.round().toString(),
                  textDirection: TextDirection.ltr,
                  style: AppTextStyles.headline.copyWith(fontSize: 22.sp),
                ),
              ),
            ),
          ),
          SizedBox(height: 2.h),
          KitCaption(label),
        ],
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  _ArcPainter({
    required this.fraction,
    required this.color,
    required this.stroke,
  });

  final double fraction;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final d = math.min(size.width, size.height * 2) - stroke;
    final rect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height - stroke / 2 - 2),
      width: d,
      height: d,
    );
    Paint p(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(rect, math.pi, math.pi, false, p(KitColors.track));
    if (fraction > 0) {
      canvas.drawArc(rect, math.pi, math.pi * fraction, false, p(color));
    }
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.fraction != fraction || old.color != color || old.stroke != stroke;
}

/// State of one warning lamp in the grid.
enum LampState { ok, warn, crit, unavailable }

/// One warning-light tile: glowing status dot above a short label.
/// [LampState.unavailable] = grey dot, no glow — "not readable", never OK.
class KitLampTile extends StatelessWidget {
  const KitLampTile({
    super.key,
    required this.label,
    required this.state,
    this.onTap,
    this.semanticsValue,
  });

  final String label;
  final LampState state;
  final VoidCallback? onTap;

  /// Spoken state, e.g. "on" / "N/A".
  final String? semanticsValue;

  @override
  Widget build(BuildContext context) {
    final dot = switch (state) {
      LampState.ok => AppColors.statusOk,
      LampState.warn => AppColors.statusWarning,
      LampState.crit => AppColors.statusCritical,
      LampState.unavailable => AppColors.textMuted,
    };
    final lit = state == LampState.warn || state == LampState.crit;
    return Semantics(
      button: onTap != null,
      label: label,
      value: semanticsValue,
      excludeSemantics: true,
      child: Material(
        color: lit
            ? dot.withValues(alpha: 0.1)
            : const Color(0x0AFFFFFF), // white 4%
        borderRadius: BorderRadius.circular(14.r),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(2.w, 10.h, 2.w, 8.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 13.r,
                  height: 13.r,
                  decoration: BoxDecoration(
                    color: dot,
                    shape: BoxShape.circle,
                    boxShadow: state == LampState.unavailable
                        ? null
                        : [BoxShadow(color: dot, blurRadius: 8.r)],
                  ),
                ),
                SizedBox(height: 6.h),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 11.sp,
                    color: lit ? dot : AppColors.textSecondary,
                    fontWeight: lit ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Button variants of the design: cyan (primary), orange (roadside),
/// ghost (cyan outline) and raised (neutral, e.g. "إلغاء").
enum KitButtonVariant { cyan, orange, ghost, raised }

class KitButton extends StatelessWidget {
  const KitButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = KitButtonVariant.cyan,
    this.icon,
    this.isLoading = false,
    this.expand = true,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final KitButtonVariant variant;
  final IconData? icon;
  final bool isLoading;
  final bool expand;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !isLoading;
    // Disabled (not loading): grey text on a raised grey fill, ~5.3:1, so
    // the label stays readable instead of fading the whole button out.
    final (Color bg, Color fg, Color? border) = onPressed == null && !isLoading
        ? (
            KitColors.raised,
            AppColors.textSecondary,
            variant == KitButtonVariant.ghost ? KitColors.line : null,
          )
        : switch (variant) {
            KitButtonVariant.cyan => (
              AppColors.accentCyan,
              AppColors.onAccent,
              null,
            ),
            KitButtonVariant.orange => (
              AppColors.accentOrange,
              AppColors.onAccent,
              null,
            ),
            KitButtonVariant.ghost => (
              Colors.transparent,
              AppColors.accentCyan,
              AppColors.accentCyan,
            ),
            KitButtonVariant.raised => (
              KitColors.raised,
              AppColors.textLight,
              null,
            ),
          };
    final radius = BorderRadius.circular(18.r);
    final child = isLoading
        ? SizedBox.square(
            dimension: 20.r,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: fg),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20.r, color: fg),
                SizedBox(width: 8.w),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(
                    fontSize: (compact ? 14 : 16).sp,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
            ],
          );
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      onTap: enabled ? onPressed : null,
      excludeSemantics: true,
      child: SizedBox(
        // .h shrinks on short phones; never below a 44 px touch target.
        height: math.max((compact ? 42 : 52).h, 44),
        width: expand ? double.infinity : null,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: border == null ? BorderSide.none : BorderSide(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16.w),
              child: Center(widthFactor: 1, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Thin progress bar (maintenance intervals, readiness, etc.).
class KitProgressBar extends StatelessWidget {
  const KitProgressBar({
    super.key,
    required this.value,
    this.tone = KitTone.ok,
  });

  /// 0.0 – 1.0.
  final double value;
  final KitTone tone;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(3.r),
      child: SizedBox(
        height: 6.h,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0x14FFFFFF)), // white 8%
            FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: value.clamp(0.0, 1.0),
              child: ColoredBox(color: tone.solid),
            ),
          ],
        ),
      ),
    );
  }
}

/// The design's toggle: cyan track + white knob when on, raised track +
/// grey knob when off. Visual by default (a row usually handles the tap);
/// pass [onChanged] to make the switch itself tappable and announced.
class KitSwitch extends StatelessWidget {
  const KitSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.enabled = true,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  /// What the switch controls, when it is announced on its own.
  final String? semanticLabel;

  static const Duration _duration = Duration(milliseconds: 200);

  @override
  Widget build(BuildContext context) {
    final track = AnimatedContainer(
      duration: _duration,
      width: 50.r,
      height: 30.r,
      decoration: BoxDecoration(
        color: value ? AppColors.accentCyan : KitColors.raised,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: value ? AppColors.accentCyan : KitColors.line,
        ),
      ),
      child: AnimatedAlign(
        duration: _duration,
        curve: Curves.easeInOut,
        alignment: value
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Container(
          width: 24.r,
          height: 24.r,
          margin: EdgeInsets.symmetric(horizontal: 2.r),
          decoration: BoxDecoration(
            color: value ? AppColors.white : AppColors.textSecondary,
            shape: BoxShape.circle,
            boxShadow: const [
              BoxShadow(color: Color(0x40000000), blurRadius: 4),
            ],
          ),
        ),
      ),
    );
    final dimmed = Opacity(opacity: enabled ? 1 : 0.45, child: track);
    if (onChanged == null) return dimmed;
    final canTap = enabled;
    return Semantics(
      label: semanticLabel,
      toggled: value,
      enabled: canTap,
      onTap: canTap ? () => onChanged!(!value) : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: canTap ? () => onChanged!(!value) : null,
        child: Padding(
          // 44 px touch target around the 30 px track.
          padding: EdgeInsets.symmetric(vertical: 7.r),
          child: dimmed,
        ),
      ),
    );
  }
}
