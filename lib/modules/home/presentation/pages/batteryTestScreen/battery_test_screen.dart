import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/battery_test.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

/// Guided battery and alternator test in three steps — engine off, while
/// starting, engine running — each graded, then one overall verdict.
class BatteryTestScreen extends StatefulWidget {
  const BatteryTestScreen({super.key});

  /// Sampling plan: [restSamples] readings to average with the engine off,
  /// [crankSamples] fast readings (one per [crankInterval]) to catch the
  /// dip while the starter turns, [runSamples] to average while running.
  static const restSamples = 5;
  static const crankSamples = 80;
  static const crankInterval = Duration(milliseconds: 100);
  static const runSamples = 10;
  static const slowInterval = Duration(milliseconds: 300);

  @override
  State<BatteryTestScreen> createState() => _BatteryTestScreenState();
}

enum _Step { rest, crank, run }

class _BatteryTestScreenState extends State<BatteryTestScreen> {
  final _obd = OBDService.instance;

  _Step? _measuring;

  /// Per step: true once measured (even when the reading came back empty).
  final _done = <_Step>{};

  double? _rest;
  double? _crankLow;
  bool _crankMissed = false;
  double? _run;

  bool get _connected => _obd.isInitialized;

  Future<void> _measure(_Step step) async {
    setState(() => _measuring = step);
    switch (step) {
      case _Step.rest:
        final s = await _obd.sampleBatteryVoltage(
          count: BatteryTestScreen.restSamples,
          interval: BatteryTestScreen.slowInterval,
        );
        _rest = BatteryTest.average(s);
      case _Step.crank:
        final s = await _obd.sampleBatteryVoltage(
          count: BatteryTestScreen.crankSamples,
          interval: BatteryTestScreen.crankInterval,
        );
        _crankLow = BatteryTest.crankingMinimum(s);
        _crankMissed = s.isNotEmpty && _crankLow == null;
      case _Step.run:
        final s = await _obd.sampleBatteryVoltage(
          count: BatteryTestScreen.runSamples,
          interval: BatteryTestScreen.slowInterval,
        );
        _run = BatteryTest.average(s);
    }
    if (!mounted) return;
    setState(() {
      _done.add(step);
      _measuring = null;
    });
  }

  void _restart() => setState(() {
        _done.clear();
        _rest = _crankLow = _run = null;
        _crankMissed = false;
      });

  // ── Formatting ────────────────────────────────────────────────────────────

  String _volts(double v) {
    final text = '${v.toStringAsFixed(1)} ${context.tr('batt_unit_v')}';
    return Directionality.of(context) == TextDirection.rtl
        ? '\u2066$text\u2069'
        : text;
  }

  (KitTone, String) _grade(BatteryGrade g) => switch (g) {
        BatteryGrade.good => (KitTone.ok, context.tr('batt_grade_good')),
        BatteryGrade.fair => (KitTone.warn, context.tr('batt_grade_fair')),
        BatteryGrade.bad => (KitTone.crit, context.tr('batt_grade_bad')),
      };

  (KitTone, String) _charge(ChargingState c) => switch (c) {
        ChargingState.charging => (KitTone.ok, context.tr('batt_charge_ok')),
        ChargingState.low => (KitTone.warn, context.tr('batt_charge_low')),
        ChargingState.notCharging => (
            KitTone.crit,
            context.tr('batt_charge_none'),
          ),
        ChargingState.overcharging => (
            KitTone.crit,
            context.tr('batt_charge_high'),
          ),
      };

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(12.w, 8.h, 20.w, 12.h),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.arrow_back, size: 22.r),
                      tooltip: context.tr('back'),
                      onPressed: () => Navigator.pop(context),
                      style: IconButton.styleFrom(
                        foregroundColor: AppColors.accentCyan,
                        backgroundColor: KitColors.card,
                        minimumSize: const Size.square(44),
                        side: const BorderSide(color: KitColors.line),
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(child: KitHeader(context.tr('batt_title'))),
                  ],
                ),
              ),
              Expanded(
                child: _connected ? _buildSteps() : _buildNotConnected(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNotConnected() {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 20.w),
        child: KitCard(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 28.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const KitIconBadge(
                Icons.bluetooth_disabled_rounded,
                tone: KitTone.crit,
                size: 64,
                bordered: true,
              ),
              SizedBox(height: 16.h),
              Text(
                context.tr('no_obd_connected'),
                textAlign: TextAlign.center,
                style: AppTextStyles.title,
              ),
              SizedBox(height: 6.h),
              Text(
                context.tr('connect_elm_first'),
                textAlign: TextAlign.center,
                style: AppTextStyles.label.copyWith(
                  fontWeight: FontWeight.w400,
                  color: AppColors.textSecondary,
                ),
              ),
              SizedBox(height: 20.h),
              KitButton(
                label: context.tr('go_to_connection'),
                icon: Icons.bluetooth_searching_rounded,
                onPressed: () =>
                    Navigator.pushNamed(context, AppRoutes.connectionscreen),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSteps() {
    final restGrade = _rest == null ? null : BatteryTest.rest(_rest!);
    final crankGrade =
        _crankLow == null ? null : BatteryTest.cranking(_crankLow!);
    final charge = _run == null ? null : BatteryTest.charging(_run!);
    final allDone = _done.length == _Step.values.length;

    return ListView(
      padding: EdgeInsets.fromLTRB(20.w, 4.h, 20.w, 24.h),
      children: [
        Text(
          context.tr('batt_intro'),
          style: AppTextStyles.label.copyWith(
            fontWeight: FontWeight.w400,
            height: 1.5,
            color: AppColors.textSecondary,
          ),
        ),
        SizedBox(height: 16.h),
        _stepCard(
          step: _Step.rest,
          title: context.tr('batt_step1_title'),
          body: context.tr('batt_step1_body'),
          button: context.tr('batt_measure'),
          value: _rest == null ? null : _volts(_rest!),
          grade: restGrade == null ? null : _grade(restGrade),
        ),
        SizedBox(height: 12.h),
        _stepCard(
          step: _Step.crank,
          title: context.tr('batt_step2_title'),
          body: context.tr('batt_step2_body'),
          button: context.tr('batt_start_measure'),
          value: _crankLow == null
              ? null
              : context
                  .tr('batt_lowest')
                  .replaceAll('{v}', _volts(_crankLow!)),
          grade: crankGrade == null ? null : _grade(crankGrade),
          message: _crankMissed ? context.tr('batt_no_crank') : null,
        ),
        SizedBox(height: 12.h),
        _stepCard(
          step: _Step.run,
          title: context.tr('batt_step3_title'),
          body: context.tr('batt_step3_body'),
          button: context.tr('batt_measure'),
          value: _run == null ? null : _volts(_run!),
          grade: charge == null ? null : _charge(charge),
          message: charge == ChargingState.low
              ? context.tr('batt_charge_low_sub')
              : null,
        ),
        if (allDone) ...[
          SizedBox(height: 18.h),
          _summary(
            BatteryTest.verdict(
              rest: restGrade,
              cranking: crankGrade,
              charging: charge,
            ),
          ),
          SizedBox(height: 12.h),
          KitButton(
            label: context.tr('batt_restart'),
            icon: Icons.replay_rounded,
            variant: KitButtonVariant.ghost,
            onPressed: _restart,
          ),
        ],
      ],
    );
  }

  Widget _stepCard({
    required _Step step,
    required String title,
    required String body,
    required String button,
    String? value,
    (KitTone, String)? grade,
    String? message,
  }) {
    final done = _done.contains(step);
    final measuring = _measuring == step;
    // Steps unlock in order; any one can be measured again once done.
    final previousDone =
        step.index == 0 || _done.contains(_Step.values[step.index - 1]);
    final enabled = _measuring == null && previousDone;
    final noReading = done && value == null && message == null;
    return KitCard(
      accent: grade?.$1.solid,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: AppTextStyles.title.copyWith(fontSize: 16.sp),
            ),
          ),
          SizedBox(height: 6.h),
          Text(
            body,
            style: AppTextStyles.label.copyWith(
              fontWeight: FontWeight.w400,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
          if (value != null || grade != null) ...[
            SizedBox(height: 12.h),
            Wrap(
              spacing: 10.w,
              runSpacing: 6.h,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (value != null)
                  Text(
                    value,
                    style: AppTextStyles.title.copyWith(
                      fontSize: 20.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                if (grade != null) KitChip(grade.$2, tone: grade.$1),
              ],
            ),
          ],
          if (message != null || noReading) ...[
            SizedBox(height: 8.h),
            Text(
              message ?? context.tr('batt_no_reading'),
              style: AppTextStyles.caption.copyWith(
                height: 1.5,
                color: KitTone.warn.color,
              ),
            ),
          ],
          SizedBox(height: 12.h),
          KitButton(
            label: measuring ? context.tr('batt_measuring') : button,
            icon: Icons.bolt_rounded,
            isLoading: measuring,
            variant: done ? KitButtonVariant.ghost : KitButtonVariant.cyan,
            compact: true,
            onPressed: enabled ? () => _measure(step) : null,
          ),
        ],
      ),
    );
  }

  Widget _summary(BatteryVerdict v) {
    final (KitTone tone, IconData icon) = switch (v) {
      BatteryVerdict.ok => (KitTone.ok, Icons.check_circle_outline_rounded),
      BatteryVerdict.watch => (KitTone.warn, Icons.visibility_outlined),
      BatteryVerdict.battery => (KitTone.crit, Icons.battery_alert_rounded),
      BatteryVerdict.alternator => (KitTone.crit, Icons.electric_bolt_rounded),
      BatteryVerdict.overcharge => (KitTone.crit, Icons.warning_amber_rounded),
    };
    return KitCard(
      key: const Key('battery_verdict'),
      accent: tone.solid,
      child: MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KitIconBadge(icon, tone: tone),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KitCaption(context.tr('batt_result')),
                  SizedBox(height: 4.h),
                  Text(
                    context.tr('batt_sum_${v.name}'),
                    style: AppTextStyles.body,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
