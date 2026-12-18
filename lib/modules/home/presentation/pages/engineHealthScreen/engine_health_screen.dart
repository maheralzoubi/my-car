import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/engine_checks.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

/// Early warnings before a fault code is set: the engine computer's own
/// per-cylinder misfire counters (service 06), and a guided fuel-trim test
/// at idle and at ~2 500 rpm that tells a vacuum leak from weak fuel
/// delivery.
class EngineHealthScreen extends StatefulWidget {
  const EngineHealthScreen({super.key});

  /// How long each fuel-trim step samples live data.
  static const trimWindow = Duration(seconds: 10);

  /// Live samples count as "idle" below, and as "raised" inside, these rpm.
  static const idleMaxRpm = 1300.0;
  static const raisedMinRpm = 2000.0;
  static const raisedMaxRpm = 3300.0;

  /// Fewer qualifying samples than this and the step asks to try again.
  static const minSamples = 3;

  @override
  State<EngineHealthScreen> createState() => _EngineHealthScreenState();
}

enum _TrimStep { idle, raised }

class _EngineHealthScreenState extends State<EngineHealthScreen> {
  final _obd = OBDService.instance;

  // Misfires.
  bool _readingMisfires = false;
  Map<int, MisfireCount>? _misfires;

  // Fuel trims.
  _TrimStep? _sampling;
  TrimReading? _idle;
  TrimReading? _raised;
  _TrimStep? _tooFew;
  StreamSubscription<OBDLiveData>? _sub;
  Timer? _timer;

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    if (_sampling != null) _obd.stopPolling();
    super.dispose();
  }

  Future<void> _readMisfires() async {
    setState(() => _readingMisfires = true);
    final counts = await _obd.getMisfireCounts();
    if (!mounted) return;
    setState(() {
      _misfires = counts;
      _readingMisfires = false;
    });
  }

  /// Samples live fuel trims for [EngineHealthScreen.trimWindow], keeping
  /// only samples at the step's engine speed.
  void _sampleTrims(_TrimStep step) {
    final b1 = <(double?, double?)>[];
    final b2 = <(double?, double?)>[];
    bool fits(double? rpm) => rpm != null &&
        switch (step) {
          _TrimStep.idle => rpm <= EngineHealthScreen.idleMaxRpm,
          _TrimStep.raised => rpm >= EngineHealthScreen.raisedMinRpm &&
              rpm <= EngineHealthScreen.raisedMaxRpm,
        };
    setState(() {
      _sampling = step;
      _tooFew = null;
    });
    _sub = _obd.liveDataStream.listen((d) {
      if (!fits(d.rpm)) return;
      b1.add((d.fuelTrimShortPct, d.fuelTrimLongPct));
      b2.add((d.fuelTrimShortB2, d.fuelTrimLongB2));
    });
    _obd.startPolling();
    _timer = Timer(EngineHealthScreen.trimWindow, () {
      _sub?.cancel();
      _sub = null;
      _obd.stopPolling();
      if (!mounted) return;
      final reading = TrimReading.average(b1, b2);
      setState(() {
        _sampling = null;
        if (b1.length < EngineHealthScreen.minSamples || reading.isEmpty) {
          _tooFew = step;
          return;
        }
        if (step == _TrimStep.idle) {
          _idle = reading;
          _raised = null;
        } else {
          _raised = reading;
        }
      });
    });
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
                    Expanded(child: KitHeader(context.tr('eh_title'))),
                  ],
                ),
              ),
              Expanded(
                child: _obd.isInitialized
                    ? ListView(
                        padding: EdgeInsets.fromLTRB(20.w, 4.h, 20.w, 24.h),
                        children: [
                          _misfireCard(),
                          SizedBox(height: 16.h),
                          _trimCard(),
                        ],
                      )
                    : _notConnected(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _notConnected() {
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

  Widget _title(String text) => Semantics(
        header: true,
        child: Text(text, style: AppTextStyles.title.copyWith(fontSize: 16.sp)),
      );

  Widget _body(String text, {Color? color}) => Text(
        text,
        style: AppTextStyles.label.copyWith(
          fontWeight: FontWeight.w400,
          height: 1.5,
          color: color ?? AppColors.textSecondary,
        ),
      );

  Widget _verdict(KitTone tone, IconData icon, String text, {Key? key}) {
    return Container(
      key: key,
      width: double.infinity,
      padding: EdgeInsets.all(12.r),
      decoration: BoxDecoration(
        color: tone.soft,
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20.r, color: tone.color),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.label.copyWith(
                fontWeight: FontWeight.w500,
                height: 1.5,
                color: tone.color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Misfire counters ──────────────────────────────────────────────────────

  Widget _misfireCard() {
    final counts = _misfires;
    final worst = counts == null ? null : MisfireCheck.worstCylinder(counts);
    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(context.tr('eh_misfire_title')),
          SizedBox(height: 6.h),
          _body(context.tr('eh_misfire_body')),
          if (counts != null) ...[
            SizedBox(height: 12.h),
            if (counts.isEmpty)
              _verdict(
                KitTone.neutral,
                Icons.info_outline_rounded,
                context.tr('eh_misfire_unsupported'),
              )
            else ...[
              for (final e in (counts.entries.toList()
                ..sort((a, b) => a.key.compareTo(b.key))))
                _cylinderRow(e.key, e.value),
              SizedBox(height: 10.h),
              if (worst == null)
                _verdict(
                  KitTone.ok,
                  Icons.check_circle_outline_rounded,
                  context.tr('eh_misfire_none'),
                  key: const Key('misfire_verdict'),
                )
              else
                _verdict(
                  MisfireCheck.level(counts[worst]!) == MisfireLevel.many
                      ? KitTone.crit
                      : KitTone.warn,
                  Icons.warning_amber_rounded,
                  context
                      .tr('eh_misfire_worst')
                      .replaceAll('{n}', '$worst'),
                  key: const Key('misfire_verdict'),
                ),
            ],
          ],
          SizedBox(height: 12.h),
          KitButton(
            label: context.tr(counts == null ? 'eh_read' : 'eh_read_again'),
            icon: Icons.manage_search_rounded,
            isLoading: _readingMisfires,
            compact: true,
            variant:
                counts == null ? KitButtonVariant.cyan : KitButtonVariant.ghost,
            onPressed: _readingMisfires ? null : _readMisfires,
          ),
        ],
      ),
    );
  }

  Widget _cylinderRow(int cyl, MisfireCount c) {
    final level = MisfireCheck.level(c);
    final tone = switch (level) {
      MisfireLevel.none => KitTone.ok,
      MisfireLevel.few => KitTone.warn,
      MisfireLevel.many => KitTone.crit,
    };
    return Padding(
      padding: EdgeInsets.only(bottom: 6.h),
      child: MergeSemantics(
        child: Row(
          children: [
            Expanded(
              child: Text(
                context.tr('eh_cylinder').replaceAll('{n}', '$cyl'),
                style: AppTextStyles.label.copyWith(color: AppColors.textLight),
              ),
            ),
            Text(
              context
                  .tr('eh_misfire_counts')
                  .replaceAll('{recent}', '${c.recent ?? '—'}')
                  .replaceAll('{avg}', '${c.average ?? '—'}'),
              style: AppTextStyles.caption,
            ),
            SizedBox(width: 8.w),
            Container(
              width: 10.r,
              height: 10.r,
              decoration: BoxDecoration(
                color: tone.solid,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Fuel trims ────────────────────────────────────────────────────────────

  String _pct(double? v) {
    if (v == null) return '—';
    final text = '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)}%';
    return Directionality.of(context) == TextDirection.rtl
        ? '\u2066$text\u2069'
        : text;
  }

  Widget _trimCard() {
    final idle = _idle;
    final verdict =
        idle == null ? null : FuelTrimCheck.verdict(idle, _raised);
    final needsRaised = verdict == TrimVerdict.leanOverall && _raised == null;
    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(context.tr('eh_trim_title')),
          SizedBox(height: 6.h),
          _body(context.tr('eh_trim_body')),
          SizedBox(height: 12.h),
          _trimStep(
            _TrimStep.idle,
            context.tr('eh_trim_idle'),
            idle,
            enabled: true,
          ),
          SizedBox(height: 10.h),
          _trimStep(
            _TrimStep.raised,
            context.tr('eh_trim_raised'),
            _raised,
            enabled: idle != null,
          ),
          if (verdict != null) ...[
            SizedBox(height: 12.h),
            _verdict(
              switch (verdict) {
                TrimVerdict.normal => KitTone.ok,
                TrimVerdict.unknown => KitTone.neutral,
                _ => KitTone.warn,
              },
              verdict == TrimVerdict.normal
                  ? Icons.check_circle_outline_rounded
                  : Icons.tips_and_updates_outlined,
              needsRaised
                  ? context.tr('eh_trim_lean_idle_only')
                  : context
                      .tr('eh_trim_${verdict.name}')
                      .replaceAll(
                        '{bank}',
                        '${FuelTrimCheck.offBank(idle!) ?? ''}',
                      ),
              key: const Key('trim_verdict'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _trimStep(
    _TrimStep step,
    String instruction,
    TrimReading? reading, {
    required bool enabled,
  }) {
    final sampling = _sampling == step;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _body(instruction, color: AppColors.textLight),
        if (reading != null) ...[
          SizedBox(height: 6.h),
          Text(
            [
              if (reading.bank1 != null)
                context
                    .tr('eh_trim_bank')
                    .replaceAll('{n}', '1')
                    .replaceAll('{v}', _pct(reading.bank1)),
              if (reading.bank2 != null)
                context
                    .tr('eh_trim_bank')
                    .replaceAll('{n}', '2')
                    .replaceAll('{v}', _pct(reading.bank2)),
            ].join('   '),
            style: AppTextStyles.title.copyWith(fontSize: 16.sp),
          ),
        ],
        if (_tooFew == step) ...[
          SizedBox(height: 6.h),
          _body(
            context.tr(
              step == _TrimStep.idle ? 'eh_trim_few_idle' : 'eh_trim_few_raised',
            ),
            color: KitTone.warn.color,
          ),
        ],
        SizedBox(height: 8.h),
        KitButton(
          label: context.tr(sampling ? 'eh_trim_sampling' : 'eh_trim_start'),
          icon: Icons.speed_rounded,
          isLoading: sampling,
          compact: true,
          variant: reading == null
              ? KitButtonVariant.cyan
              : KitButtonVariant.ghost,
          onPressed: enabled && _sampling == null
              ? () => _sampleTrims(step)
              : null,
        ),
      ],
    );
  }
}
