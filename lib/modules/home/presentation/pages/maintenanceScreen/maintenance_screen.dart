import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/maintenance_service.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

class MaintenanceScreen extends StatefulWidget {
  const MaintenanceScreen({super.key});

  @override
  State<MaintenanceScreen> createState() => _MaintenanceScreenState();
}

class _MaintenanceScreenState extends State<MaintenanceScreen> {
  final _svc = MaintenanceService.instance;
  bool _loading = true;

  /// VIN of the connected car, for the maker-specific service jobs below.
  String? _vin;

  /// Whether this car's maker has a battery-registration routine we know.
  bool _canRegisterBattery = false;

  /// A service job is in flight.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _svc.load().then((_) {
      if (mounted) setState(() => _loading = false);
    });
    _loadCar();
  }

  /// Reads the VIN once, to decide which service jobs this car supports.
  Future<void> _loadCar() async {
    if (!OBDService.instance.isInitialized) return;
    final vin = await OBDService.instance.getVin();
    if (!mounted) return;
    setState(() {
      _vin = vin;
      _canRegisterBattery = OBDService.instance
          .availableActions(vin)
          .contains(CarAction.registerBattery);
    });
  }

  /// Tells the car a new battery is fitted. Asks first: sent with the old
  /// battery still in the car it makes the charging worse, and nothing in
  /// the result would reveal that — the module accepts it either way.
  Future<void> _registerBattery() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: KitColors.card,
        title: Text(
          dialogCtx.tr('register_battery_title'),
          style: AppTextStyles.title,
        ),
        content: Text(
          dialogCtx.tr('register_battery_body'),
          style: AppTextStyles.caption,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(dialogCtx.tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(dialogCtx.tr('register_battery')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    final result = await OBDService.instance.runAction(
      _vin,
      CarAction.registerBattery,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            switch (result.status) {
              CommandStatus.done => context.tr('register_battery_done'),
              CommandStatus.unsupported => context.tr(
                'register_battery_unsupported',
              ),
              _ => [
                context.tr('register_battery_failed'),
                ?result.detail,
              ].join('\n\n'),
            },
          ),
          duration: const Duration(seconds: 8),
        ),
      );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              if (_loading)
                const Expanded(
                  child: Center(
                    child: CircularProgressIndicator(
                      color: AppColors.accentCyan,
                    ),
                  ),
                )
              else ...[
                _buildMileageCard(),
                // Works on any car the adapter is plugged into.
                if (OBDService.instance.isInitialized)
                  Padding(
                    padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 0),
                    child: KitButton(
                      label: context.tr('batt_open'),
                      icon: Icons.battery_std_rounded,
                      variant: KitButtonVariant.ghost,
                      onPressed: () =>
                          Navigator.pushNamed(context, AppRoutes.batteryTest),
                    ),
                  ),
                // Only where the maker has a routine for it and the car is
                // on the other end: a button that cannot work is worse
                // than no button on a service screen.
                if (_canRegisterBattery)
                  Padding(
                    padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 0),
                    child: KitButton(
                      label: context.tr('register_battery'),
                      icon: Icons.battery_charging_full_rounded,
                      variant: KitButtonVariant.ghost,
                      onPressed: _busy ? null : _registerBattery,
                    ),
                  ),
                Expanded(
                  child: ListView.separated(
                    padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 20.h),
                    itemCount: _svc.items.length,
                    separatorBuilder: (_, _) => SizedBox(height: 10.h),
                    itemBuilder: (_, i) => _buildItemCard(_svc.items[i]),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(4.w, 8.h, 16.w, 8.h),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back, color: AppColors.accentCyan),
            tooltip: context.tr('back'),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(child: KitHeader(context.tr('maintenance_tracker'))),
        ],
      ),
    );
  }

  // ── Odometer card ─────────────────────────────────────────────────────────

  Widget _buildMileageCard() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      child: KitCard(
        accent: AppColors.accentCyan,
        padding: EdgeInsetsDirectional.fromSTEB(16.w, 12.h, 8.w, 12.h),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KitCaption(context.tr('current_mileage')),
                  SizedBox(height: 4.h),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text.rich(
                      TextSpan(
                        text: _fmtKm(_svc.currentMileageKm),
                        style: AppTextStyles.headline.copyWith(
                          fontSize: 26.sp,
                        ),
                        children: [
                          TextSpan(
                            text: ' ${context.tr('unit_km')}',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12.sp,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                    ),
                  ),
                ],
              ),
            ),
            // 44px touch target around the small "Set" chip.
            Semantics(
              button: true,
              child: InkWell(
                onTap: _showSetMileageDialog,
                borderRadius: BorderRadius.circular(999),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: 44.r, minHeight: 44.r),
                  child: Center(
                    widthFactor: 1,
                    child: KitChip(
                      context.tr('set'),
                      tone: KitTone.cyan,
                      icon: Icons.edit_outlined,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Item card ─────────────────────────────────────────────────────────────

  Widget _buildItemCard(MaintenanceItem item) {
    final km = _svc.currentMileageKm;
    final overdue = item.isOverdue(km);
    final due = item.isDue(km);

    // Status is unknown until the user logs a service — no chip and no bar
    // then; the "Never serviced" line + Log button prompt them instead.
    final KitTone? tone;
    final String statusLine;
    final String? chipText;
    if (!item.hasHistory) {
      tone = null;
      statusLine = context.tr('never_serviced');
      chipText = null;
    } else if (overdue) {
      tone = KitTone.crit;
      statusLine = context.tr('maint_line_overdue');
      chipText = context.tr('status_overdue');
    } else if (due) {
      tone = KitTone.warn;
      statusLine = context.tr('maint_line_due');
      chipText = context.tr('status_due_soon');
    } else {
      tone = KitTone.ok;
      statusLine = context.tr('maint_line_ok');
      chipText = context.tr('status_ok');
    }

    final used = _usedFraction(item);
    final lastLine = item.lastServiceDate != null
        ? context.tr('maint_last_service').replaceAll(
                '{date}', _formatDate(item.lastServiceDate!)) +
            (item.lastMileageKm != null
                ? '  •  ${_fmtKm(item.lastMileageKm!)} ${context.tr('unit_km')}'
                : '')
        : null;
    final intervalLine = context
        .tr('maint_interval')
        .replaceAll('{km}', _fmtKm(item.intervalKm.toDouble()))
        .replaceAll('{days}', '${item.intervalDays}');

    return KitCard(
      padding: EdgeInsetsDirectional.fromSTEB(14.w, 12.h, 8.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _itemName(item),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      statusLine,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12.sp,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (chipText != null) ...[
                SizedBox(width: 8.w),
                KitChip(chipText, tone: tone!),
              ],
              _logButton(item),
            ],
          ),
          if (tone != null) ...[
            SizedBox(height: 10.h),
            Padding(
              padding: EdgeInsetsDirectional.only(end: 6.w),
              child: Semantics(
                label: context
                    .tr('maint_used_pct')
                    .replaceAll('{n}', '${(used * 100).round()}'),
                child: KitProgressBar(value: used, tone: tone),
              ),
            ),
          ],
          SizedBox(height: 8.h),
          if (lastLine != null)
            Text(lastLine, style: AppTextStyles.caption),
          Text(intervalLine, style: AppTextStyles.caption),
        ],
      ),
    );
  }

  /// "Log" action: a cyan text button with a 44px touch target.
  Widget _logButton(MaintenanceItem item) => Semantics(
    button: true,
    child: InkWell(
      onTap: () => _logService(item),
      borderRadius: BorderRadius.circular(12.r),
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: 44.r, minHeight: 44.r),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 8.w),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.add_task_rounded,
                size: 16.r,
                color: AppColors.accentCyan,
              ),
              SizedBox(width: 4.w),
              Text(
                context.tr('log_label'),
                style: AppTextStyles.label.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accentCyan,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<void> _logService(MaintenanceItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: KitColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: const BorderSide(color: KitColors.line),
        ),
        title: Text(
          context.tr('maint_log_title').replaceAll('{name}', _itemName(item)),
          style: AppTextStyles.title,
        ),
        content: Text(
          context
              .tr('maint_log_msg')
              .replaceAll('{km}', _svc.currentMileageKm.toStringAsFixed(0)),
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(
              context.tr('cancel'),
              style: const TextStyle(color: AppColors.accentCyan),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: _primaryButtonStyle,
            child: Text(context.tr('confirm')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _svc.logService(item.id);
      if (mounted) setState(() {});
    }
  }

  void _showSetMileageDialog() {
    final ctrl = TextEditingController(
      text: _svc.currentMileageKm.toStringAsFixed(0),
    );
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: KitColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: const BorderSide(color: KitColors.line),
        ),
        title: Text(
          context.tr('set_current_mileage'),
          style: AppTextStyles.title,
        ),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          textDirection: TextDirection.ltr,
          style: AppTextStyles.body,
          decoration: InputDecoration(
            labelText: context.tr('mileage_km'),
            labelStyle: const TextStyle(color: AppColors.accentCyan),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12.r),
              borderSide: const BorderSide(color: KitColors.line),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12.r),
              borderSide: const BorderSide(color: AppColors.accentCyan),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              context.tr('cancel'),
              style: const TextStyle(color: AppColors.accentCyan),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              final km = double.tryParse(ctrl.text);
              if (km != null) {
                await _svc.setMileage(km);
                if (mounted) setState(() {});
              }
              if (mounted) Navigator.pop(context);
            },
            style: _primaryButtonStyle,
            child: Text(context.tr('save')),
          ),
        ],
      ),
    );
  }

  ButtonStyle get _primaryButtonStyle => ElevatedButton.styleFrom(
    backgroundColor: AppColors.accentCyan,
    foregroundColor: AppColors.onAccent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.r)),
  );

  // ── Helpers ───────────────────────────────────────────────────────────────

  /// How much of the service interval is used up (0–1), by distance or by
  /// time — whichever is further along. 1.0 once overdue.
  double _usedFraction(MaintenanceItem item) {
    var f = 0.0;
    if (item.lastMileageKm != null && item.intervalKm > 0) {
      f = (_svc.currentMileageKm - item.lastMileageKm!) / item.intervalKm;
    }
    if (item.lastServiceDate != null && item.intervalDays > 0) {
      final days = DateTime.now().difference(item.lastServiceDate!).inDays;
      final byTime = days / item.intervalDays;
      if (byTime > f) f = byTime;
    }
    return f.clamp(0.0, 1.0);
  }

  /// Localized name for a built-in item; falls back to the stored name.
  String _itemName(MaintenanceItem item) {
    final key = 'maint_item_${item.id}';
    final label = context.tr(key);
    return label == key ? item.name : label;
  }

  /// 84300 → "84,300".
  static String _fmtKm(double km) {
    final s = km.toStringAsFixed(0);
    final neg = s.startsWith('-');
    final digits = neg ? s.substring(1) : s;
    final b = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) b.write(',');
      b.write(digits[i]);
    }
    return neg ? '-$b' : b.toString();
  }

  /// ISO date wrapped in a left-to-right isolate so it isn't reordered
  /// ("02-08-2026") inside Arabic text.
  String _formatDate(DateTime d) =>
      '\u2066${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}\u2069';
}
