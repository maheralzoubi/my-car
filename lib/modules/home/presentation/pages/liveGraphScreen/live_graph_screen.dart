import 'dart:async';
import 'dart:collection';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

// ── Sensor channel definition ─────────────────────────────────────────────────

class _Channel {
  final String id;

  /// Localization key of the chip / legend / tooltip label.
  final String labelKey;

  /// Unit symbol, shown as-is in both languages ("rpm", "°C", "%" …) unless
  /// [unitKey] is set.
  final String unit;

  /// Localization key for a unit that has an Arabic form ("km/h" → "كم/س").
  final String? unitKey;
  final Color color;
  final double maxY;
  final double? Function(OBDLiveData) extract;

  /// The live value behind this channel, to tell "the car has no such
  /// sensor" from "no sample yet".
  final OBDReading reading;

  const _Channel({
    required this.id,
    required this.reading,
    required this.labelKey,
    required this.unit,
    this.unitKey,
    required this.color,
    required this.maxY,
    required this.extract,
  });
}

const _kMaxPoints = 60; // 60 samples × 3 s poll = last 3 minutes

final _arabicLetters = RegExp(
  '[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
);

/// Direction a "value unit" reading is laid out in: left-to-right for digits
/// with Latin / symbol units ("91°C", "2400 rpm"), right-to-left when the
/// unit is Arabic ("62 كم/س").
TextDirection _readingDirection(String reading) =>
    _arabicLetters.hasMatch(reading) ? TextDirection.rtl : TextDirection.ltr;

// ── Screen ────────────────────────────────────────────────────────────────────

class LiveGraphScreen extends StatefulWidget {
  const LiveGraphScreen({super.key});

  @override
  State<LiveGraphScreen> createState() => _LiveGraphScreenState();
}

class _LiveGraphScreenState extends State<LiveGraphScreen> {
  // Line colors: RPM cyan and speed orange as in the design; the others are
  // distinct hues so any combination of active lines stays tellable apart.
  static final List<_Channel> _channels = [
    _Channel(id: 'rpm', reading: OBDReading.rpm,    labelKey: 'lg_ch_rpm',     unit: 'rpm',  color: AppColors.accentCyan,    maxY: 8000, extract: (d) => d.rpm),
    _Channel(id: 'speed', reading: OBDReading.speed,  labelKey: 'lg_ch_speed',   unit: 'km/h', unitKey: 'unit_kmh', color: AppColors.accentOrange,  maxY: 200,  extract: (d) => d.speedKmh),
    _Channel(id: 'coolant', reading: OBDReading.coolantTemp,labelKey: 'lg_ch_coolant', unit: '°C',   color: AppColors.statusWarning, maxY: 130,  extract: (d) => d.coolantTempC),
    _Channel(id: 'load', reading: OBDReading.engineLoad,   labelKey: 'lg_ch_load',    unit: '%',    color: const Color(0xFFB388FF), maxY: 100,  extract: (d) => d.engineLoad),
    _Channel(id: 'stft', reading: OBDReading.fuelTrimShortB1,   labelKey: 'lg_ch_stft',    unit: '%',    color: AppColors.statusOk,      maxY: 30,   extract: (d) => d.fuelTrimShortPct),
    _Channel(id: 'ltft', reading: OBDReading.fuelTrimLongB1,   labelKey: 'lg_ch_ltft',    unit: '%',    color: const Color(0xFFFF6A84), maxY: 30,   extract: (d) => d.fuelTrimLongPct),
    _Channel(id: 'map', reading: OBDReading.map,    labelKey: 'lg_ch_map',     unit: 'kPa',  color: const Color(0xFF64B5F6), maxY: 150,  extract: (d) => d.mapKpa),
    _Channel(id: 'timing', reading: OBDReading.timingAdvance, labelKey: 'lg_ch_timing',  unit: '°',    color: const Color(0xFFCDDC39), maxY: 40,   extract: (d) => d.timingAdvanceDeg),
    _Channel(id: 'o2b1s1', reading: OBDReading.o2B1S1, labelKey: 'lg_ch_o2b1s1',  unit: 'V',    color: const Color(0xFFF06292), maxY: 1.3,  extract: (d) => d.o2B1S1Voltage),
    _Channel(id: 'o2b1s2', reading: OBDReading.o2B1S2, labelKey: 'lg_ch_o2b1s2',  unit: 'V',    color: const Color(0xFFF8BBD0), maxY: 1.3,  extract: (d) => d.o2B1S2Voltage),
    // Wide-band upstream sensor (0124/0134) and diesel channels; they only
    // collect points on cars that advertise those PIDs.
    _Channel(id: 'lambda', reading: OBDReading.lambdaB1S1, labelKey: 'lg_ch_lambda',  unit: 'λ',    color: const Color(0xFFCE93D8), maxY: 2,    extract: (d) => d.lambdaB1S1),
    _Channel(id: 'rail', reading: OBDReading.fuelRailPressure,   labelKey: 'lg_ch_rail',    unit: 'MPa',  color: const Color(0xFF26A69A), maxY: 250,  extract: (d) => d.fuelRailPressureKpa == null ? null : d.fuelRailPressureKpa! / 1000),
    _Channel(id: 'pedal', reading: OBDReading.acceleratorPedal,  labelKey: 'lg_ch_pedal',   unit: '%',    color: const Color(0xFFFFA726), maxY: 100,  extract: (d) => d.acceleratorPedalPct),
  ];

  // Which channels are toggled on
  final Set<String> _active = {'rpm', 'speed', 'coolant'};

  // Ring buffer: id → list of (x, y) points
  final Map<String, Queue<FlSpot>> _buffers = {
    for (final c in _channels) c.id: Queue<FlSpot>(),
  };

  int _tick = 0;
  StreamSubscription<OBDLiveData>? _sub;
  // Only drives the "Live" / "Disconnected" chip.
  StreamSubscription<OBDConnectionState>? _stateSub;

  @override
  void initState() {
    super.initState();
    _sub = OBDService.instance.liveDataStream.listen(_onSample);
    _stateSub = OBDService.instance.connectionStateStream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  // Readings the connected car doesn't provide (from the last sample).
  Set<OBDReading> _unsupported = OBDService.instance.currentData.unsupported;

  void _onSample(OBDLiveData data) {
    if (!mounted) return;
    setState(() {
      _tick++;
      _unsupported = data.unsupported;
      for (final ch in _channels) {
        final val = ch.extract(data);
        if (val == null) continue;
        final q = _buffers[ch.id]!;
        q.add(FlSpot(_tick.toDouble(), val));
        if (q.length > _kMaxPoints) q.removeFirst();
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _stateSub?.cancel();
    super.dispose();
  }

  /// Samples are arriving (or the link is up and they are about to).
  bool get _isLive {
    final s = OBDService.instance.connectionState;
    if (s == OBDConnectionState.lost) return false;
    return s == OBDConnectionState.connected || _tick > 0;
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
              _buildToggleRow(),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 16.h),
                  child: KitCard(
                    padding: EdgeInsets.fromLTRB(10.w, 14.h, 14.w, 12.h),
                    child: Column(
                      children: [
                        Expanded(child: _buildChart()),
                        SizedBox(height: 10.h),
                        _buildLegend(),
                      ],
                    ),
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
    final live = _isLive;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(4.w, 8.h, 16.w, 4.h),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back, color: AppColors.accentCyan),
            tooltip: context.tr('back'),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(
            child: KitHeader(
              context.tr('live_data_graph'),
              trailing: live
                  ? KitChip(context.tr('lg_live'), tone: KitTone.ok)
                  : KitChip(context.tr('disconnected')),
            ),
          ),
        ],
      ),
    );
  }

  // ── Channel toggle chips ──────────────────────────────────────────────────

  Widget _buildToggleRow() {
    return SizedBox(
      height: 44.h,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 16.w),
        itemCount: _channels.length,
        separatorBuilder: (_, _) => SizedBox(width: 6.w),
        itemBuilder: (_, i) {
          final ch = _channels[i];
          final on = _active.contains(ch.id);
          return Semantics(
            button: true,
            selected: on,
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => setState(() {
                // The last active channel can't be switched off.
                if (on && _active.length > 1) {
                  _active.remove(ch.id);
                } else {
                  _active.add(ch.id);
                }
              }),
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 6.h,
                  ),
                  decoration: BoxDecoration(
                    color: on
                        ? ch.color.withValues(alpha: 0.16)
                        : KitTone.neutral.soft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    context.tr(ch.labelKey),
                    style: AppTextStyles.label.copyWith(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: on ? ch.color : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ── Chart ─────────────────────────────────────────────────────────────────

  Widget _buildChart() {
    final activeChannels = _channels.where((c) => _active.contains(c.id)).toList();
    if (activeChannels.isEmpty) {
      return _chartMessage(Icons.touch_app_outlined, context.tr('select_channel'));
    }

    final lines = <LineChartBarData>[];
    // lineChannels[i] is the channel drawn as lines[i]. Channels without data
    // yet are skipped, so this is NOT activeChannels — the tooltip must look
    // the channel up by the touched line's barIndex, not by list position.
    final lineChannels = <_Channel>[];
    for (final ch in activeChannels) {
      final pts = _buffers[ch.id]!.toList();
      if (pts.isEmpty) continue;
      lineChannels.add(ch);

      // Normalise to 0–100 scale for unified Y axis
      final normalised = pts.map((p) => FlSpot(p.x, (p.y / ch.maxY) * 100)).toList();

      lines.add(LineChartBarData(
        spots: normalised,
        isCurved: true,
        curveSmoothness: 0.2,
        preventCurveOverShooting: true,
        color: ch.color,
        barWidth: 2.2,
        isStrokeCapRound: true,
        dotData: const FlDotData(show: false),
      ));
    }

    if (lines.isEmpty) {
      return _isLive
          ? _chartMessage(Icons.show_chart_rounded, context.tr('lg_waiting'))
          : _chartMessage(Icons.link_off_rounded, context.tr('obd_not_connected'));
    }

    // The chart itself is forced LTR; labels keep the app's direction.
    final textDirection = Directionality.of(context);

    // X range: last _kMaxPoints ticks
    final minX = (_tick - _kMaxPoints).toDouble();
    final maxX = _tick.toDouble();

    final chart = LineChart(
      LineChartData(
        minX: minX, maxX: maxX,
        minY: 0,    maxY: 100,
        clipData: const FlClipData.all(),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: 25,
          getDrawingHorizontalLine: (_) => const FlLine(
            color: Color(0x12FFFFFF), // white 7%
            strokeWidth: 1,
          ),
        ),
        titlesData: const FlTitlesData(show: false),
        borderData: FlBorderData(show: false),
        lineBarsData: lines,
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => KitColors.raised,
            tooltipRoundedRadius: 10.r,
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItems: (spots) {
              return spots.map((s) {
                final ch = lineChannels[s.barIndex];
                final real = (s.y / 100) * ch.maxY;
                final reading = _reading(ch, real);
                // A Latin reading inside Arabic text sits in an LTR isolate
                // (U+2066…U+2069) so "91°C" doesn't turn into "C°91".
                final value =
                    textDirection == TextDirection.rtl &&
                        _readingDirection(reading) == TextDirection.ltr
                    ? '\u2066$reading\u2069'
                    : reading;
                return LineTooltipItem(
                  '${context.tr(ch.labelKey)}: $value',
                  AppTextStyles.caption.copyWith(
                    color: ch.color,
                    fontWeight: FontWeight.w600,
                  ),
                  textDirection: textDirection,
                );
              }).toList();
            },
          ),
        ),
      ),
      duration: const Duration(milliseconds: 0), // no animation — real-time
    );

    return Column(
      children: [
        // Time runs left → right ("now" on the right) in both languages.
        Expanded(
          child: Directionality(textDirection: TextDirection.ltr, child: chart),
        ),
        SizedBox(height: 6.h),
        // The time axis caption follows the chart, not the reading order:
        // oldest end on the left, "now" on the right — also in Arabic. Each
        // label keeps the app's text direction.
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Directionality(
                  textDirection: textDirection,
                  child: KitCaption(
                    context
                        .tr('lg_window')
                        .replaceAll('{n}', '${_kMaxPoints * 3 ~/ 60}'),
                    key: const Key('lg_window_caption'),
                  ),
                ),
              ),
              SizedBox(width: 8.w),
              Text(
                context.tr('lg_now'),
                key: const Key('lg_now_caption'),
                textDirection: textDirection,
                style: AppTextStyles.caption,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chartMessage(IconData icon, String text) => Center(
    child: Padding(
      padding: EdgeInsets.all(16.r),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          KitIconBadge(icon, tone: KitTone.neutral, size: 48),
          SizedBox(height: 12.h),
          Text(
            text,
            textAlign: TextAlign.center,
            style: AppTextStyles.label.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    ),
  );

  /// Value with a precision that suits the channel's range: "2400", "12.5",
  /// "0.45".
  static String _fmt(_Channel ch, double v) =>
      v.toStringAsFixed(ch.maxY >= 100 ? 0 : (ch.maxY >= 10 ? 1 : 2));

  /// Localized unit of a channel ("km/h" / "كم/س"; symbols stay as-is).
  String _unit(_Channel ch) =>
      ch.unitKey == null ? ch.unit : context.tr(ch.unitKey!);

  /// Value + unit, spaced the same way everywhere: degree and percent signs
  /// sit on the number ("91°C", "12.5%", "8°"), word units take a space
  /// ("2400 rpm", "62 km/h", "0.45 V").
  String _reading(_Channel ch, double v) {
    final unit = _unit(ch);
    final attached = unit.startsWith('°') || unit == '%';
    return '${_fmt(ch, v)}${attached ? '' : ' '}$unit';
  }

  // ── Legend (current values) ────────────────────────────────────────────────

  Widget _buildLegend() {
    final active = _channels.where((c) => _active.contains(c.id)).toList();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Wrap(
        spacing: 14.w,
        runSpacing: 6.h,
        children: active.map((ch) {
          final q = _buffers[ch.id]!;
          final reading = q.isNotEmpty
              ? _reading(ch, q.last.y)
              : _unsupported.contains(ch.reading)
              ? context.tr('dash_lamp_na')
              : '--';
          return MergeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 12.w,
                  height: 3.h,
                  decoration: BoxDecoration(
                    color: ch.color,
                    borderRadius: BorderRadius.circular(2.r),
                  ),
                ),
                SizedBox(width: 6.w),
                Text(
                  context.tr(ch.labelKey),
                  style: AppTextStyles.caption,
                ),
                SizedBox(width: 4.w),
                Text(
                  reading,
                  textDirection: _readingDirection(reading),
                  style: AppTextStyles.caption.copyWith(
                    color: ch.color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}
