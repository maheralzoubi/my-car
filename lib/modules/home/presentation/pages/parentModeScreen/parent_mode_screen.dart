import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

/// Parent mode: where another driver is, how fast they go, and the alerts
/// that watch them. A roadmap feature ("coming soon" in the presentation):
/// there is no live source yet, so the screen shows sample values and says
/// so in its header chip and notice.
class ParentModeScreen extends StatefulWidget {
  const ParentModeScreen({super.key});

  @override
  State<ParentModeScreen> createState() => _ParentModeScreenState();
}

class _ParentModeScreenState extends State<ParentModeScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  bool locationTracking = true;
  bool speedAlerts = true;
  bool geoFence = false;
  int speedLimit = 100;

  /// Starts with the default limit as real text (not a faint hint), so the
  /// value reads at full contrast.
  late final TextEditingController _speedLimitController =
      TextEditingController(text: '$speedLimit');

  // DEMO data: there is no live source (no GPS trip feed or backend for a
  // tracked driver), so the screen shows fixed sample values and says so via
  // [_buildDemoNotice]. Display strings are localized in [_buildStatsGrid].
  int currentSpeed = 120;
  static const int _demoDriveMinutes = 135;
  static const int _demoDistanceKm = 145;
  static const int _demoAvgSpeedKmh = 95;

  // Sample map: navy streets in the style of the roadside tracking map.
  static const Color _mapStreet = Color(0xFF1B3047);
  static const Color _mapBlock = Color(0xFF12243A);

  bool get _overLimit => speedAlerts && currentSpeed > speedLimit;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _speedLimitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        navy: true,
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 24.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildDemoNotice(),
                      SizedBox(height: 12.h),
                      _buildMapCard(),
                      SizedBox(height: 12.h),
                      _buildStatsGrid(),
                      SizedBox(height: 24.h),
                      _buildSettingsSection(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(4.w, 8.h, 16.w, 8.h),
      child: Row(
        children: [
          IconButton(
            tooltip: context.tr('back'),
            icon: Icon(
              Icons.arrow_back,
              color: AppColors.accentCyan,
              size: 24.r,
            ),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(
            child: KitHeader(
              context.tr('parent_mode'),
              trailing: KitChip(context.tr('demo_badge'), tone: KitTone.warn),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDemoNotice() {
    return KitCard(
      padding: EdgeInsets.all(12.r),
      child: Row(
        children: [
          KitIconBadge(
            Icons.info_outline_rounded,
            tone: KitTone.warn,
            size: 34,
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Text(
              context.tr('parent_demo_notice'),
              style: AppTextStyles.label.copyWith(
                fontWeight: FontWeight.w400,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMapCard() {
    final radius = BorderRadius.circular(20.r);
    return Container(
      height: 230.h,
      decoration: BoxDecoration(
        color: _mapBlock,
        borderRadius: radius,
        border: Border.all(
          color: _overLimit
              ? KitTone.crit.solid.withValues(alpha: 0.45)
              : KitColors.line,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(painter: _MapGridPainter(_mapStreet)),
            ),
            _buildCarMarker(),
            _buildSpeedBadge(),
            if (_overLimit) _buildAlertBadge(),
          ],
        ),
      ),
    );
  }

  /// Pulsing location dot, like the driver dot on the roadside map.
  Widget _buildCarMarker() {
    return Center(
      child: AnimatedBuilder(
        animation: _pulseController,
        builder: (context, child) {
          final t = _pulseController.value;
          return SizedBox.square(
            dimension: 110.r,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Transform.scale(
                  scale: 0.45 + t * 0.55,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.accentCyan.withValues(
                        alpha: 0.18 * (1 - t),
                      ),
                      border: Border.all(
                        color: AppColors.accentCyan.withValues(alpha: 1 - t),
                        width: 2,
                      ),
                    ),
                  ),
                ),
                child!,
              ],
            ),
          );
        },
        child: Container(
          width: 44.r,
          height: 44.r,
          decoration: BoxDecoration(
            color: AppColors.accentCyan,
            shape: BoxShape.circle,
            border: Border.all(color: KitColors.screen, width: 3),
            boxShadow: [
              BoxShadow(
                color: AppColors.accentCyan.withValues(alpha: 0.5),
                blurRadius: 18,
              ),
            ],
          ),
          child: Icon(
            Icons.directions_car_rounded,
            color: AppColors.onAccent,
            size: 22.r,
          ),
        ),
      ),
    );
  }

  /// Current speed: red ring above the limit, green within it.
  Widget _buildSpeedBadge() {
    final tone = currentSpeed > speedLimit ? KitTone.crit : KitTone.ok;
    return PositionedDirectional(
      top: 12.r,
      end: 12.r,
      child: Semantics(
        label: context.tr('parent_speed_limit'),
        value: '$currentSpeed ${context.tr('parent_kmh')}',
        excludeSemantics: true,
        child: Container(
          width: 74.r,
          height: 74.r,
          decoration: BoxDecoration(
            color: KitColors.card,
            shape: BoxShape.circle,
            border: Border.all(color: tone.solid, width: 3),
            boxShadow: [
              BoxShadow(
                color: tone.solid.withValues(alpha: 0.35),
                blurRadius: 18,
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$currentSpeed',
                textDirection: TextDirection.ltr,
                style: AppTextStyles.headline.copyWith(
                  fontSize: 24.sp,
                  height: 1.05,
                  color: tone.color,
                ),
              ),
              Text(
                context.tr('parent_kmh'),
                style: AppTextStyles.caption.copyWith(fontSize: 10.sp),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAlertBadge() {
    return PositionedDirectional(
      bottom: 12.r,
      start: 12.r,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: KitColors.card,
          borderRadius: BorderRadius.circular(999),
        ),
        child: KitChip(
          context.tr('parent_speed_alert'),
          tone: KitTone.crit,
          icon: Icons.warning_amber_rounded,
        ),
      ),
    );
  }

  /// Two rows of two cards whose height follows their content.
  Widget _buildStatsGrid() {
    final hours = _demoDriveMinutes ~/ 60;
    final minutes = _demoDriveMinutes % 60;
    final cards = [
      _buildStatCard(
        Icons.place_outlined,
        KitTone.cyan,
        context.tr('parent_current_location'),
        context.tr('parent_demo_location'),
      ),
      _buildStatCard(
        Icons.schedule_rounded,
        KitTone.cyan,
        context.tr('parent_drive_time'),
        context
            .tr('parent_duration_hm')
            .replaceAll('{h}', '$hours')
            .replaceAll('{m}', '$minutes'),
      ),
      _buildStatCard(
        Icons.route_outlined,
        KitTone.cyan,
        context.tr('parent_distance'),
        context.tr('parent_value_km').replaceAll('{n}', '$_demoDistanceKm'),
      ),
      _buildStatCard(
        Icons.speed_rounded,
        KitTone.cyan,
        context.tr('parent_avg_speed'),
        context.tr('parent_value_kmh').replaceAll('{n}', '$_demoAvgSpeedKmh'),
      ),
    ];
    Widget row(Widget a, Widget b) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: a),
          SizedBox(width: 10.w),
          Expanded(child: b),
        ],
      ),
    );
    return Column(
      children: [
        row(cards[0], cards[1]),
        SizedBox(height: 10.h),
        row(cards[2], cards[3]),
      ],
    );
  }

  Widget _buildStatCard(
    IconData icon,
    KitTone tone,
    String label,
    String value,
  ) {
    return KitCard(
      padding: EdgeInsets.all(12.r),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KitIconBadge(icon, tone: tone, size: 32),
            SizedBox(height: 10.h),
            KitCaption(label),
            SizedBox(height: 4.h),
            Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.title.copyWith(
                fontSize: 16.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            context.tr('parent_tracking_settings'),
            style: AppTextStyles.title.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        SizedBox(height: 10.h),
        _buildSettingCard(
          Icons.my_location_rounded,
          context.tr('parent_location_tracking'),
          context.tr('parent_location_tracking_sub'),
          locationTracking,
          (value) => setState(() => locationTracking = value),
        ),
        _buildSpeedLimitCard(),
        _buildSettingCard(
          Icons.notifications_active_outlined,
          context.tr('parent_speed_alerts'),
          context.tr('parent_speed_alerts_sub'),
          speedAlerts,
          (value) => setState(() => speedAlerts = value),
        ),
        _buildSettingCard(
          Icons.fence_outlined,
          context.tr('parent_geo_fence'),
          context.tr('parent_geo_fence_sub'),
          geoFence,
          (value) => setState(() => geoFence = value),
        ),
      ],
    );
  }

  Widget _settingText(String title, String description) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
        ),
        SizedBox(height: 2.h),
        Text(
          description,
          style: AppTextStyles.label.copyWith(
            fontWeight: FontWeight.w400,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  /// The whole card toggles (a large touch target); the switch is the
  /// visual state.
  Widget _buildSettingCard(
    IconData icon,
    String title,
    String description,
    bool value,
    void Function(bool) onChanged,
  ) {
    return Padding(
      padding: EdgeInsets.only(bottom: 10.h),
      child: Semantics(
        toggled: value,
        child: KitCard(
          onTap: () => onChanged(!value),
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
          child: MergeSemantics(
            child: Row(
              children: [
                KitIconBadge(
                  icon,
                  tone: value ? KitTone.cyan : KitTone.neutral,
                  size: 38,
                ),
                SizedBox(width: 12.w),
                Expanded(child: _settingText(title, description)),
                SizedBox(width: 10.w),
                KitSwitch(value: value),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSpeedLimitCard() {
    return Padding(
      padding: EdgeInsets.only(bottom: 10.h),
      child: KitCard(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
        child: Row(
          children: [
            KitIconBadge(Icons.speed_rounded, tone: KitTone.cyan, size: 38),
            SizedBox(width: 12.w),
            Expanded(
              child: _settingText(
                context.tr('parent_speed_limit'),
                context.tr('parent_alert_when_exceeded'),
              ),
            ),
            SizedBox(width: 10.w),
            // Light text on a raised field with a cyan outline: the value
            // reads at full contrast (the old cyan-on-teal hint did not).
            Container(
              width: 76.w,
              padding: EdgeInsets.symmetric(horizontal: 8.w),
              decoration: BoxDecoration(
                color: KitColors.raised,
                border: Border.all(
                  color: AppColors.accentCyan.withValues(alpha: 0.55),
                ),
                borderRadius: BorderRadius.circular(14.r),
              ),
              child: TextField(
                controller: _speedLimitController,
                textAlign: TextAlign.center,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(3),
                ],
                style: AppTextStyles.headline.copyWith(
                  fontSize: 18.sp,
                  color: AppColors.textLight,
                ),
                cursorColor: AppColors.accentCyan,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 12.h),
                  hintText: '100',
                  // Shown only when cleared (the limit falls back to 100).
                  hintStyle: AppTextStyles.headline.copyWith(
                    fontSize: 18.sp,
                    color: AppColors.textSecondary,
                  ),
                ),
                onChanged: (value) {
                  setState(() {
                    speedLimit = int.tryParse(value) ?? 100;
                  });
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sample street grid: wide avenues and narrow side streets.
class _MapGridPainter extends CustomPainter {
  _MapGridPainter(this.street);

  final Color street;

  @override
  void paint(Canvas canvas, Size size) {
    final avenue = Paint()
      ..color = street
      ..strokeWidth = 9;
    final side = Paint()
      ..color = street.withValues(alpha: 0.6)
      ..strokeWidth = 3;

    const spacing = 46.0;
    var i = 0;
    for (double x = 18; x < size.width; x += spacing, i++) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        i.isEven ? avenue : side,
      );
    }
    i = 0;
    for (double y = 22; y < size.height; y += spacing, i++) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        i.isOdd ? avenue : side,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MapGridPainter oldDelegate) =>
      oldDelegate.street != street;
}
