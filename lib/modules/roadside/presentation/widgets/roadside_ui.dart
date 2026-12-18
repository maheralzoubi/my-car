import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/ui_kit/ui_kit.dart';
import '../../data/models/service_type.dart';

/// Shared pieces of the roadside flow in the presentation design: localized
/// service names, the raised square icon button used on maps and top bars,
/// the bottom sheet card, and the dark map style.

/// Localized name / description for a [ServiceType]. (The model's
/// `label` / `description` stay English — they are data, also sent to and
/// matched by tests and the backend mapping.)
extension RoadsideServiceText on ServiceType {
  String get _key => switch (this) {
    ServiceType.flatbedTowing => 'flatbed_towing',
    ServiceType.batteryJump => 'battery_jump',
    ServiceType.tireRepair => 'tire_repair',
    ServiceType.carTowing => 'car_towing',
    ServiceType.batteryReplacement => 'battery_replacement',
    ServiceType.fuelDelivery => 'fuel_delivery',
  };

  String localizedLabel(BuildContext context) => context.tr('rs_svc_$_key');

  String localizedDescription(BuildContext context) =>
      context.tr('rs_svc_${_key}_desc');
}

/// [key] translated, with `{name}` placeholders filled from [args].
String trArgs(BuildContext context, String key, Map<String, Object> args) {
  var s = context.tr(key);
  args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
  return s;
}

/// Left-to-right isolate (LRI … PDI): keeps `$170` / `02/11/2026 18:40`
/// reading left to right inside Arabic sentences ("من $65", "$170 نقداً")
/// instead of the bidi algorithm flipping it to `170$`.
const _lri = '\u2066';
const _pdi = '\u2069';

/// The one dollar format of the roadside flow, in English and Arabic:
/// `$150`, or `$77.50` when the amount has cents (or [decimals] is given,
/// e.g. 2 on a receipt), always as an LTR isolate so it can be dropped into
/// any translated sentence.
String roadsideMoney(num value, {int? decimals}) {
  final d = decimals ?? (_hasCents(value) ? 2 : 0);
  return '$_lri\$${value.toStringAsFixed(d)}$_pdi';
}

bool _hasCents(num value) => (value * 100).round() % 100 != 0;

/// How a backend quote is split for the customer. The quote is everything
/// the customer pays — the backend prices a job as catalog base fee +
/// distance (`estimatedPrice`) and the driver collects exactly that (or the
/// driver-confirmed `finalPrice`) in cash; there is no extra fee on top.
///
/// The lines never go negative and always add up to [total]: a quote below
/// the catalog base fee is shown as base fee = quote, distance fee = 0.
class RoadsidePriceBreakdown {
  RoadsidePriceBreakdown._(this.baseFee, this.distanceFee, this.total);

  factory RoadsidePriceBreakdown.of(ServiceType service, double quote) {
    // Whole cents, so the lines add up to the total exactly.
    final totalCents = math.max(0, (quote * 100).round());
    final baseCents = math.min((service.basePrice * 100).round(), totalCents);
    return RoadsidePriceBreakdown._(
      baseCents / 100,
      (totalCents - baseCents) / 100,
      totalCents / 100,
    );
  }

  final double baseFee;
  final double distanceFee;

  /// The amount due — what [roadsideMoney] shows on the request button,
  /// tracking and the receipt.
  final double total;

  /// Decimals for every line of one breakdown, so `$65` / `$12.50` never mix
  /// in the same card.
  int get decimals =>
      _hasCents(baseFee) || _hasCents(distanceFee) || _hasCents(total) ? 2 : 0;
}

/// The one date-time format of the roadside flow (local time), per locale:
/// English `Nov 2, 2026 · 6:40 PM`; Arabic numeric `02/11/2026 · 18:40`
/// (no English month names in Arabic UI) as an LTR isolate.
String roadsideDateTime(DateTime value, Locale locale) {
  final dt = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final minutes = two(dt.minute);
  if (locale.languageCode == 'ar') {
    return '$_lri${two(dt.day)}/${two(dt.month)}/${dt.year} · '
        '${two(dt.hour)}:$minutes$_pdi';
  }
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final ampm = dt.hour >= 12 ? 'PM' : 'AM';
  return '${months[dt.month - 1]} ${dt.day}, ${dt.year} · '
      '$hour12:$minutes $ampm';
}

/// 44px raised rounded-square icon button (back, my location, call) with a
/// tooltip, sitting on the map or in a top bar.
class RoadsideSquareButton extends StatelessWidget {
  const RoadsideSquareButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.tone,
    this.size = 44,
    this.child,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Tints the icon and border (e.g. cyan for "my location"); neutral if null.
  final KitTone? tone;
  final double size;

  /// Replaces the icon (e.g. a progress spinner while busy).
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final color = tone?.color ?? AppColors.textLight;
    final radius = BorderRadius.circular(14.r);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Material(
          color: KitColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: tone?.solid.withValues(alpha: 0.4) ?? KitColors.line,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox.square(
              dimension: size.r,
              child: Center(
                child: child ?? Icon(icon, color: color, size: 20.r),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Back button in the flow's style (only when there is a route to pop).
class RoadsideBackButton extends StatelessWidget {
  const RoadsideBackButton({super.key, this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => RoadsideSquareButton(
    icon: Icons.arrow_back_ios_new_rounded,
    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
    onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
  );
}

/// Top bar of the scrolling roadside screens: back button, title, trailing.
class RoadsideTopBar extends StatelessWidget {
  const RoadsideTopBar({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 8.h),
      child: Row(
        children: [
          if (canPop) ...[const RoadsideBackButton(), SizedBox(width: 12.w)],
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.title.copyWith(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (trailing != null) ...[SizedBox(width: 8.w), trailing!],
        ],
      ),
    );
  }
}

/// Bottom sheet card over a map: card color, rounded top, hairline border,
/// drag handle, bottom safe-area padding.
class RoadsideSheet extends StatelessWidget {
  const RoadsideSheet({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Container(
      decoration: BoxDecoration(
        color: KitColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        border: const Border(top: BorderSide(color: KitColors.line)),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24)],
      ),
      padding: EdgeInsets.fromLTRB(20.w, 10.h, 20.w, 20.h + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40.w,
              height: 4.h,
              margin: EdgeInsets.only(bottom: 14.h),
              decoration: BoxDecoration(
                color: AppColors.textMuted,
                borderRadius: BorderRadius.circular(2.r),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Small grey caption over a number + unit, LTR (the design's sheet metrics:
/// "متوسط وقت الوصول  15 دقيقة"). No card of its own.
class RoadsideInlineMetric extends StatelessWidget {
  const RoadsideInlineMetric({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.valueColor,
  });

  final String label;
  final String value;
  final String? unit;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          KitCaption(label),
          SizedBox(height: 4.h),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text.rich(
              TextSpan(
                text: value,
                style: AppTextStyles.headline.copyWith(
                  fontSize: 18.sp,
                  color: valueColor ?? AppColors.textLight,
                ),
                children: [
                  if (unit != null)
                    TextSpan(
                      text: ' $unit',
                      style: AppTextStyles.caption.copyWith(fontSize: 11.sp),
                    ),
                ],
              ),
              textDirection: TextDirection.ltr,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Circle with a driver's initials (orange soft fill).
class RoadsideAvatar extends StatelessWidget {
  const RoadsideAvatar(this.initials, {super.key, this.size = 52});

  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size.r,
        height: size.r,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: KitTone.orange.soft,
          border: Border.all(
            color: AppColors.accentOrange.withValues(alpha: 0.35),
          ),
        ),
        child: Text(
          initials,
          textDirection: TextDirection.ltr,
          style: AppTextStyles.title.copyWith(
            fontSize: (size * 0.3).sp,
            fontWeight: FontWeight.w700,
            color: AppColors.accentOrange,
          ),
        ),
      ),
    );
  }
}

/// Dark Google Maps style shared by the roadside map screens (navy water,
/// near-black land — matches the design's map mockup).
const roadsideDarkMapStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#0d0d0d"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#746855"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#242f3e"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#1a1a1a"}]},
  {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#212121"}]},
  {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#9ca5b3"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#2d2d2d"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#0a1929"}]},
  {"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#515c6d"}]}
]
''';
