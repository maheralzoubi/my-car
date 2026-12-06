import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

// ── Public widget ──────────────────────────────────────────────────────────────

/// Live-data dial in the MyCar presentation style: a semicircle arc on the
/// kit's track color, the reading (left-to-right, also in Arabic) inside the
/// arc and a caption under it. Above [dangerAt] the arc and the number turn
/// red; the end of the scale past [dangerAt] is tinted red.
class OBDGauge extends StatelessWidget {
  const OBDGauge({
    super.key,
    required this.value,
    required this.max,
    required this.label,
    required this.unit,
    required this.color,
    this.dangerAt,   // value above which the arc turns red
    this.decimals = 0,
    this.unsupported = false,
    this.unsupportedLabel = 'N/A',
  });

  /// Without a value: the car doesn't provide this reading, so the dial
  /// shows [unsupportedLabel] instead of '--' ("not here yet").
  final bool unsupported;
  final String unsupportedLabel;

  final double? value;
  final double max;
  final String label;
  final String unit;
  final Color color;
  final double? dangerAt;
  final int decimals;

  static final _arabic = RegExp(r'[\u0600-\u06FF]');

  @override
  Widget build(BuildContext context) {
    final fraction = value != null && max > 0
        ? (value! / max).clamp(0.0, 1.0)
        : 0.0;
    final inDanger = dangerAt != null && value != null && value! >= dangerAt!;
    final numberColor = value == null
        ? AppColors.textMuted
        : inDanger
        ? KitTone.crit.color
        : AppColors.textLight;
    // "RPM" / "rpm": don't print the same word twice.
    final showUnit =
        unit.isNotEmpty && unit.toLowerCase() != label.toLowerCase();
    // Symbol units (rpm, km/h) always read left to right; a localized
    // word unit (Arabic كم/س) keeps the ambient direction.
    final unitDirection =
        _arabic.hasMatch(unit) ? null : TextDirection.ltr;

    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 1 / 0.62,
            child: CustomPaint(
              painter: _GaugePainter(
                fraction: fraction,
                color: color,
                dangerFraction: dangerAt != null && max > 0
                    ? (dangerAt! / max).clamp(0.0, 1.0)
                    : null,
              ),
              child: Align(
                alignment: const Alignment(0, 0.95),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20.r),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          value != null
                              ? value!.toStringAsFixed(decimals)
                              : unsupported
                              ? unsupportedLabel
                              : '--',
                          textDirection: value == null && unsupported
                              ? null
                              : TextDirection.ltr,
                          style: AppTextStyles.headline.copyWith(
                            fontSize: 22.sp,
                            height: 1.1,
                            color: numberColor,
                          ),
                        ),
                        if (showUnit)
                          Text(
                            unit,
                            textDirection: unitDirection,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 10.sp,
                              height: 1.2,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: 4.h),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
          ),
        ],
      ),
    );
  }
}

// ── Painter ────────────────────────────────────────────────────────────────────

class _GaugePainter extends CustomPainter {
  const _GaugePainter({
    required this.fraction,
    required this.color,
    this.dangerFraction,
  });

  final double fraction;
  final Color color;
  final double? dangerFraction;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.075;
    // Semicircle sitting on the bottom edge, from 9 o'clock to 3 o'clock.
    final d = min(size.width, size.height * 2) - stroke;
    final rect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height - stroke / 2 - 2),
      width: d,
      height: d,
    );
    const start = pi;
    const sweep = pi;

    // ── 1. Track ────────────────────────────────────────────────────────────
    Paint arcPaint(Color c, {StrokeCap cap = StrokeCap.round}) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = cap;

    canvas.drawArc(rect, start, sweep, false, arcPaint(KitColors.track));

    // ── 2. Danger zone tint (end of the scale) ─────────────────────────────
    final df = dangerFraction;
    if (df != null && df < 1) {
      canvas.drawArc(
        rect,
        start + sweep * df,
        sweep * (1 - df),
        false,
        arcPaint(
          AppColors.statusCritical.withValues(alpha: 0.28),
          cap: StrokeCap.butt,
        ),
      );
    }

    // ── 3. Value arc ────────────────────────────────────────────────────────
    if (fraction <= 0) return;
    if (df != null && fraction > df) {
      canvas.drawArc(
        rect,
        start,
        sweep * df,
        false,
        arcPaint(color),
      );
      canvas.drawArc(
        rect,
        start + sweep * df,
        sweep * (fraction - df),
        false,
        arcPaint(AppColors.statusCritical),
      );
    } else {
      canvas.drawArc(rect, start, sweep * fraction, false, arcPaint(color));
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.dangerFraction != dangerFraction;
}
