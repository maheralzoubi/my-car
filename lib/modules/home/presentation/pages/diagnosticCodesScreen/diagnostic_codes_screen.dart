import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/ai_mechanic_service.dart';
import '../../../../../core/services/dtc_advice.dart';
import '../../../../../core/services/dtc_history_service.dart';
import '../../../../../core/services/dtc_repository.dart';
import '../../../../../core/services/engine_checks.dart';
import '../../../../../core/services/inspection_readiness.dart';
import '../../../../../core/services/maintenance_service.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import 'freeze_frame_info.dart';

// ── Bidi helper ───────────────────────────────────────────────────────────────

final _arabicLetters = RegExp(
  '[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
);

/// A reading made only of digits and Latin / symbol units ("91°C", "850 rpm",
/// "12.5%", "35 kPa") is wrapped in a left-to-right isolate (U+2066…U+2069)
/// inside right-to-left text; otherwise the bidi algorithm shows "91°C" as
/// "C°91". Readings with an Arabic unit ("0 كم/س") already read correctly
/// right-to-left and are left alone.
String _ltrValue(String value, TextDirection direction) =>
    direction == TextDirection.rtl && !_arabicLetters.hasMatch(value)
    ? '\u2066$value\u2069'
    : value;

// ── DTC view model ─────────────────────────────────────────────────────────────

class _DtcItem {
  final String code;
  final String description;
  final String system;
  final String severity;
  final bool isPending; // true = mode 07 code, not yet confirmed by ECU
  final Map<String, String> freezeFrame; // sensor snapshot when fault occurred
  /// When this code was last cleared; non-null means it came back since.
  final DateTime? clearedAt;

  const _DtcItem({
    required this.code,
    required this.description,
    required this.system,
    required this.severity,
    this.isPending = false,
    this.freezeFrame = const {},
    this.clearedAt,
  });

  _DtcItem withFreezeFrame(Map<String, String> frame) => _DtcItem(
    code: code,
    description: description,
    system: system,
    severity: severity,
    isPending: isPending,
    freezeFrame: frame,
    clearedAt: clearedAt,
  );
}

// ── Screen ────────────────────────────────────────────────────────────────────

class DiagnosticCodesScreen extends StatefulWidget {
  /// Inject a custom [DtcRepository] (useful in tests to avoid real I/O).
  final DtcRepository? repository;

  const DiagnosticCodesScreen({super.key, this.repository});

  @override
  State<DiagnosticCodesScreen> createState() => _DiagnosticCodesScreenState();
}

class _DiagnosticCodesScreenState extends State<DiagnosticCodesScreen> {
  late final DtcRepository _repo = widget.repository ?? DtcRepository();

  bool _loading = false;
  bool _clearing = false;
  String? _errorMessage;
  List<_DtcItem> _dtcItems = [];
  String _selectedFilter = 'All';
  ReadinessResult? _readiness;

  /// How long ago the codes were cleared (PIDs 0130/0131/014E/0121).
  ClearInfo? _clearInfo;

  /// This car's maker profile id ('bmw'…), for maker-specific advice:
  /// from the VIN, else the maker the driver chose. Null when unknown.
  String? _makerId;
  bool _makerResolved = false;

  static const _filters = ['All', 'Engine', 'Chassis', 'Body', 'Network'];

  @override
  void initState() {
    super.initState();
    _fetchDtcs();
    _fetchMonitors();
  }

  Future<void> _fetchMonitors() async {
    if (!OBDService.instance.isInitialized) return;
    final monitors = await OBDService.instance.getReadinessMonitors();
    if (!mounted) return;
    setState(() => _readiness = monitors);
    final cleared = await OBDService.instance.getClearInfo();
    if (!mounted) return;
    setState(() => _clearInfo = cleared);
  }

  // ── Export report ─────────────────────────────────────────────────────────

  Future<void> _exportReport(BuildContext shareContext) async {
    String t(String key) => context.tr(key);
    final d = OBDService.instance.currentData;
    final device =
        OBDService.instance.connectedDeviceName ?? t('report_default_adapter');
    final now = DateTime.now();
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    final buf = StringBuffer();
    buf.writeln('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
    buf.writeln('  ${t('report_title')}');
    buf.writeln('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
    buf.writeln('${t('report_date')}     : $dateStr');
    buf.writeln('${t('report_adapter')}  : $device');
    buf.writeln();

    // ── Fault codes ──────────────────────────────────────────────────────
    final confirmed = _dtcItems.where((i) => !i.isPending).toList();
    final pending = _dtcItems.where((i) => i.isPending).toList();

    buf.writeln(
      '── ${t('report_fault_codes').replaceAll('{n}', '${_dtcItems.length}')} ──────────────',
    );
    if (_dtcItems.isEmpty) {
      buf.writeln('  ${t('report_no_codes')}');
    } else {
      for (final item in confirmed) {
        buf.writeln(
          '  [${t('severity_${item.severity}').toUpperCase()}] ${item.code}',
        );
        buf.writeln('    ${item.description}');
        if (item.freezeFrame.isNotEmpty) {
          buf.writeln('    ${t('report_freeze_frame')}');
          item.freezeFrame.forEach(
            (k, v) => buf.writeln(
              '      ${_freezeFrameLabel(k)}: ${_freezeFrameValue(v)}',
            ),
          );
        }
      }
      if (pending.isNotEmpty) {
        buf.writeln();
        buf.writeln('  ${t('report_pending_codes')}');
        for (final item in pending) {
          buf.writeln(
            '  [${t('report_pending_tag')}] ${item.code}  ${item.description}',
          );
        }
      }
    }

    // ── Readiness monitors ───────────────────────────────────────────────
    if (_readiness != null && _readiness!.monitors.isNotEmpty) {
      buf.writeln();
      buf.writeln('── ${t('report_emissions')} ─────────────────────────');
      buf.writeln(
        '  ${t('report_mil_line').replaceAll('{state}', t(_readiness!.milOn ? 'report_on' : 'report_off')).replaceAll('{n}', '${_readiness!.dtcCount}')}',
      );
      for (final m in _readiness!.monitors) {
        final status = switch (m.status) {
          MonitorStatus.ready => '✓ ${t('monitor_ready')}',
          MonitorStatus.notReady => '✗ ${t('monitor_not_ready')}',
          MonitorStatus.notApplicable => '⬜ ${t('monitor_na')}',
        };
        buf.writeln('  $status  ${_monitorLabel(m.name)}');
      }
    }

    // ── Live sensor readings ─────────────────────────────────────────────
    buf.writeln();
    buf.writeln('── ${t('report_live_sensors')} ────────────────────────');
    void sensor(String label, double? v, String unit) {
      final val = v != null ? '${v.toStringAsFixed(1)} $unit' : t('monitor_na');
      buf.writeln('  $label: $val');
    }

    String bank(String key, int n) => t(key).replaceAll('{n}', '$n');
    sensor(t('report_sensor_rpm'), d.rpm, t('report_unit_rpm'));
    sensor(t('report_sensor_speed'), d.speedKmh, t('unit_kmh'));
    sensor(t('report_sensor_coolant'), d.coolantTempC, '°C');
    sensor(t('report_sensor_load'), d.engineLoad, '%');
    sensor(t('report_sensor_throttle'), d.throttlePct, '%');
    sensor(t('report_sensor_fuel'), d.fuelLevelPct, '%');
    sensor(t('report_sensor_battery'), d.batteryVoltage, 'V');
    sensor(t('report_sensor_oil'), d.oilTempC, '°C');
    sensor(t('report_sensor_iat'), d.intakeAirTempC, '°C');
    sensor(bank('report_sensor_stft', 1), d.fuelTrimShortPct, '%');
    sensor(bank('report_sensor_ltft', 1), d.fuelTrimLongPct, '%');
    if (d.fuelTrimShortB2 != null) {
      sensor(bank('report_sensor_stft', 2), d.fuelTrimShortB2, '%');
    }
    if (d.fuelTrimLongB2 != null) {
      sensor(bank('report_sensor_ltft', 2), d.fuelTrimLongB2, '%');
    }
    String o2(int b, int s) =>
        t('report_sensor_o2').replaceAll('{b}', '$b').replaceAll('{s}', '$s');
    if (d.o2B1S1Voltage != null) sensor(o2(1, 1), d.o2B1S1Voltage, 'V');
    if (d.o2B1S2Voltage != null) sensor(o2(1, 2), d.o2B1S2Voltage, 'V');
    if (d.o2B2S1Voltage != null) sensor(o2(2, 1), d.o2B2S1Voltage, 'V');

    buf.writeln();
    buf.writeln('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
    buf.writeln(t('report_generated_by'));
    final subject = t('report_subject').replaceAll('{date}', dateStr);

    // Text-only share: shareXFiles asserts a non-empty file list.
    final box = shareContext.findRenderObject() as RenderBox?;
    await Share.share(
      buf.toString(),
      subject: subject,
      sharePositionOrigin: box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size,
    );
  }

  /// Localized name of a readiness monitor (the adapter reports English).
  String _monitorLabel(String name) {
    const keys = {
      'Misfire': 'monitor_misfire',
      'Fuel System': 'monitor_fuel_system',
      'Components': 'monitor_components',
      'Catalyst': 'monitor_catalyst',
      'Heated Catalyst': 'monitor_heated_catalyst',
      'Evap System': 'monitor_evap',
      'Secondary Air': 'monitor_secondary_air',
      'A/C System': 'monitor_ac',
      'O2 Sensor': 'monitor_o2',
      'O2 Sensor Heater': 'monitor_o2_heater',
      'EGR / VVT': 'monitor_egr_vvt',
      'NMHC Catalyst': 'monitor_nmhc',
      'NOx / SCR': 'monitor_nox_scr',
      'Boost Pressure': 'monitor_boost',
      'Exhaust Gas Sensor': 'monitor_exhaust_sensor',
      'PM Filter': 'monitor_pm_filter',
    };
    final key = keys[name];
    return key == null ? name : context.tr(key);
  }

  String _freezeFrameLabel(String name) => freezeFrameLabel(name, context.tr);

  String _freezeFrameValue(String value) => freezeFrameValue(value, context.tr);

  // ── Data loading ──────────────────────────────────────────────────────────

  Future<void> _fetchDtcs() async {
    if (!OBDService.instance.isInitialized) {
      setState(() {
        _errorMessage = 'not_connected';
        _dtcItems = [];
      });
      return;
    }

    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final codes = await OBDService.instance.getDtcs();
      final history = DtcHistoryService.instance;
      await history.ensureLoaded();
      if (!mounted) return;

      final isArabic = Localizations.localeOf(context).languageCode == 'ar';
      final lang = isArabic ? 'ar' : 'en';
      final noDescription = context.tr('dtc_no_description');

      final items = await Future.wait(
        codes.map((raw) async {
          // Codes prefixed with '~' are mode-07 pending codes.
          final isPending = raw.startsWith('~');
          final code = isPending ? raw.substring(1) : raw;
          final desc = await _repo.getDtcDescription(code, languageCode: lang);
          return _DtcItem(
            code: code,
            // Never repeat the bare code as its own description.
            description: (desc == null || desc.trim().isEmpty)
                ? noDescription
                : desc,
            system: _systemFromCode(code),
            severity: _severityFromCode(code),
            isPending: isPending,
            clearedAt: history.clearedAt(code),
          );
        }),
      );

      if (!mounted) return;
      setState(() => _dtcItems = items);
      await _resolveMaker();
      _publishScan();

      // Record this scan in history and keep maintenance mileage in sync.
      final mileage = MaintenanceService.instance.currentMileageKm;
      await history.record(codes: codes, mileageKm: mileage);

      // Fetch freeze frame after the list is shown so it doesn't block rendering.
      // Mode 02 stores ONE snapshot shared by all confirmed codes.
      if (items.any((i) => !i.isPending)) {
        final ff = await OBDService.instance.getFreezeFrame();
        if (!mounted || ff.isEmpty) return;
        setState(() {
          _dtcItems = _dtcItems
              .map((item) => item.isPending ? item : item.withFreezeFrame(ff))
              .toList();
        });
        _publishScan();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'fetch_error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Once per screen: the VIN the dashboard already read, else one read
  /// now, else the driver's own choice of maker.
  Future<void> _resolveMaker() async {
    if (_makerResolved) return;
    _makerResolved = true;
    final obd = OBDService.instance;
    await obd.loadChosenProfile();
    final vin = obd.lastVin ?? await obd.getVin();
    if (!mounted) return;
    setState(() => _makerId = obd.profileFor(vin)?.id);
  }

  Future<void> _clearCodes() async {
    setState(() => _clearing = true);
    final cleared = [for (final i in _dtcItems) i.code];
    final ok = await OBDService.instance.clearDtcs();
    if (ok) {
      // Remembered so a later scan can say which faults came back.
      await DtcHistoryService.instance.recordCleared(cleared);
    }
    if (!mounted) return;
    if (ok) {
      // Re-scan immediately to confirm all codes were erased.
      await _fetchDtcs();
      if (mounted) setState(() => _clearing = false);
    } else {
      setState(() => _clearing = false);
      // Most often the ECU refused mode 04 ("7F 04 22", conditions not
      // correct) because the engine is running — tell the user how to retry.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: KitColors.raised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14.r),
            side: BorderSide(color: KitTone.crit.solid.withValues(alpha: 0.5)),
          ),
          content: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: KitTone.crit.color,
                size: 20.r,
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  context.tr('failed_clear_codes_hint'),
                  style: AppTextStyles.label.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
          duration: const Duration(seconds: 8),
        ),
      );
    }
  }

  // ── DTC metadata helpers ──────────────────────────────────────────────────

  String _systemFromCode(String code) {
    if (code.isEmpty) return 'Unknown';
    switch (code[0].toUpperCase()) {
      case 'P':
        return 'Engine';
      case 'C':
        return 'Chassis';
      case 'B':
        return 'Body';
      case 'U':
        return 'Network';
      default:
        return 'Unknown';
    }
  }

  String _severityFromCode(String code) {
    // The advice's driving verdict, so the list never calls a loose fuel
    // cap critical while its solution screen says the car is safe to drive.
    final fromAdvice = DtcAdvice.lookup(code)?.severity;
    if (fromAdvice != null) return fromAdvice;
    if (code.length < 2) return 'warning';
    // P0xxx/C0xxx/B0xxx/U0xxx = SAE standard = treat as critical
    // P1xxx/C1xxx etc = manufacturer specific = info
    final digit = code.length > 1 ? code[1] : '0';
    if (digit == '0') return 'critical';
    if (digit == '1') return 'info';
    return 'warning';
  }

  /// Localized label for an internal system / filter id ('All', 'Engine', …).
  String _systemLabel(String system) {
    switch (system) {
      case 'All':
        return context.tr('all');
      case 'Engine':
        return context.tr('engine');
      case 'Chassis':
        return context.tr('system_chassis');
      case 'Body':
        return context.tr('body');
      case 'Network':
        return context.tr('network');
      default:
        return context.tr('system_unknown');
    }
  }

  /// Severity → design tone: critical = red, warning = yellow, info = cyan.
  KitTone _severityTone(String severity) => switch (severity) {
    'critical' => KitTone.crit,
    'warning' => KitTone.warn,
    _ => KitTone.cyan,
  };

  IconData _severityIcon(String severity) => switch (severity) {
    'critical' => Icons.error_outline_rounded,
    'warning' => Icons.warning_amber_rounded,
    _ => Icons.info_outline_rounded,
  };

  /// "3 أكواد" / "3 codes" — Arabic needs the dual and the 11+ form.
  String _countLabel(int n) {
    final key = switch (n) {
      1 => 'dtc_codes_count_one',
      2 => 'dtc_codes_count_two',
      >= 3 && <= 10 => 'dtc_codes_count_few',
      _ => 'dtc_codes_count_many',
    };
    return context.tr(key).replaceAll('{n}', '$n');
  }

  // ── Filtering ─────────────────────────────────────────────────────────────

  List<_DtcItem> get _filtered {
    if (_selectedFilter == 'All') return _dtcItems;
    return _dtcItems.where((d) => d.system == _selectedFilter).toList();
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  bool get _showData => !_loading && _errorMessage == null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              _buildTopBar(),
              Padding(
                padding: EdgeInsets.fromLTRB(20.w, 0, 20.w, 12.h),
                child: KitHeader(
                  context.tr('diagnostic_codes'),
                  trailing: _showData ? _countChip() : null,
                ),
              ),
              Expanded(child: _buildBody()),
              if (_dtcItems.isNotEmpty) _buildExportBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _countChip() {
    final n = _dtcItems.length;
    final tone = n == 0
        ? KitTone.ok
        : _dtcItems.any((d) => d.severity == 'critical')
        ? KitTone.crit
        : KitTone.warn;
    return KitChip(_countLabel(n), tone: tone);
  }

  Widget _buildTopBar() {
    return Padding(
      padding: EdgeInsets.fromLTRB(12.w, 8.h, 12.w, 4.h),
      child: Row(
        children: [
          _TopBarButton(
            icon: Icons.arrow_back,
            tooltip: context.tr('back'),
            onPressed: () => Navigator.pop(context),
          ),
          const Spacer(),
          if (_loading || _clearing)
            Padding(
              padding: EdgeInsetsDirectional.only(end: 12.w),
              child: SizedBox.square(
                dimension: 18.r,
                child: const CircularProgressIndicator(
                  color: AppColors.accentCyan,
                  strokeWidth: 2,
                ),
              ),
            ),
          _TopBarButton(
            icon: Icons.refresh,
            tooltip: context.tr('scan_again'),
            onPressed: _loading ? null : _fetchDtcs,
          ),
          if (_dtcItems.isNotEmpty) ...[
            SizedBox(width: 8.w),
            _TopBarButton(
              icon: Icons.clear_all,
              tooltip: context.tr('clear_codes_action'),
              onPressed: _clearing ? null : _showClearDialog,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return _buildLoading();
    if (_errorMessage == 'not_connected') return _buildNotConnected();
    if (_errorMessage != null) return _buildError();
    return _buildList();
  }

  // ── States ────────────────────────────────────────────────────────────────

  Widget _buildLoading() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 40.r,
            child: const CircularProgressIndicator(
              color: AppColors.accentCyan,
              strokeWidth: 3,
            ),
          ),
          SizedBox(height: 16.h),
          Text(
            context.tr('reading_codes'),
            textAlign: TextAlign.center,
            style: AppTextStyles.label.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildNotConnected() {
    return _StateView(
      icon: Icons.bluetooth_disabled_rounded,
      tone: KitTone.crit,
      title: context.tr('no_obd_connected'),
      message: context.tr('connect_elm_first'),
      action: KitButton(
        label: context.tr('go_to_connection'),
        icon: Icons.bluetooth_searching_rounded,
        onPressed: () =>
            Navigator.pushNamed(context, AppRoutes.connectionscreen),
      ),
    );
  }

  Widget _buildError() {
    return _StateView(
      icon: Icons.error_outline_rounded,
      tone: KitTone.crit,
      title: context.tr('failed_read_codes'),
      action: KitButton(
        label: context.tr('retry'),
        icon: Icons.replay_rounded,
        onPressed: _fetchDtcs,
      ),
    );
  }

  Widget _buildEmpty() {
    final filteredOut = _dtcItems.isNotEmpty;
    return KitCard(
      padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 28.h),
      child: Column(
        children: [
          KitIconBadge(
            filteredOut
                ? Icons.filter_alt_off_outlined
                : Icons.check_circle_outline_rounded,
            tone: filteredOut ? KitTone.neutral : KitTone.ok,
            size: 56,
            bordered: !filteredOut,
          ),
          SizedBox(height: 14.h),
          Text(
            context.tr(filteredOut ? 'dtc_filter_empty' : 'no_codes_found'),
            textAlign: TextAlign.center,
            style: AppTextStyles.title,
          ),
          SizedBox(height: 6.h),
          Text(
            context.tr(
              filteredOut ? 'dtc_filter_empty_sub' : 'no_stored_codes',
            ),
            textAlign: TextAlign.center,
            style: AppTextStyles.label.copyWith(
              fontWeight: FontWeight.w400,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  // ── Data ──────────────────────────────────────────────────────────────────

  Widget _buildList() {
    final items = _filtered;
    final gap = SizedBox(height: 12.h);
    // Horizontal insets are applied per block (not on the list) so the
    // filter chip row can scroll edge to edge.
    Widget inset(Widget child) => Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: child,
    );
    return ListView(
      padding: EdgeInsets.only(bottom: 20.h),
      children: [
        inset(_buildSummary()),
        if (_readiness != null && _readiness!.monitors.isNotEmpty) ...[
          gap,
          inset(_buildReadinessMonitors()),
        ],
        if (_dtcItems.isNotEmpty) ...[gap, _buildFilters()],
        gap,
        if (items.isEmpty)
          inset(_buildEmpty())
        else
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: EdgeInsets.fromLTRB(20.w, 0, 20.w, 12.h),
              child: _buildCodeItem(items[i], i),
            ),
      ],
    );
  }

  /// Hands this scan to the AI mechanic bubble, so it can talk about
  /// these codes from any screen. Every code goes, filtered out or not:
  /// they are often one fault seen from several sides.
  void _publishScan() {
    AiScanStore.latest.value = AiScan(
      vehicle: AiVehicle.of(OBDService.instance.lastVin),
      codes: [
        for (final item in _dtcItems)
          AiCode(
            item.code,
            description: item.description,
            pending: item.isPending,
            freezeFrame: item.freezeFrame,
            clearedAt: item.clearedAt,
            advice: offlineAdviceFor(item.code, maker: _makerId),
          ),
      ],
    );
  }

  Widget _buildSummary() {
    final confirmed = _dtcItems.where((d) => !d.isPending).length;
    final pending = _dtcItems.where((d) => d.isPending).length;
    final critical = _dtcItems.where((d) => d.severity == 'critical').length;

    Widget metric(String label, int count, KitTone tone) => Expanded(
      child: KitMetric(
        label: label,
        value: '$count',
        compact: true,
        valueColor: count > 0 ? tone.color : AppColors.textLight,
      ),
    );

    return Row(
      children: [
        metric(context.tr('dtc_confirmed'), confirmed, KitTone.warn),
        SizedBox(width: 8.w),
        metric(context.tr('dtc_pending'), pending, KitTone.cyan),
        SizedBox(width: 8.w),
        metric(context.tr('severity_critical'), critical, KitTone.crit),
      ],
    );
  }

  Widget _buildReadinessMonitors() {
    final readiness = _readiness!;
    final monitors = readiness.monitors;
    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const KitIconBadge(Icons.checklist_rtl_rounded, size: 36),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  context.tr('emissions_readiness'),
                  style: AppTextStyles.label.copyWith(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          ..._inspectionVerdict(readiness),
          ..._clearedRecently(),
          SizedBox(height: 12.h),
          Wrap(
            spacing: 8.w,
            runSpacing: 6.h,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              KitChip(
                context.tr(readiness.milOn ? 'mil_on' : 'mil_off'),
                tone: readiness.milOn ? KitTone.crit : KitTone.ok,
                icon: readiness.milOn
                    ? Icons.warning_amber_rounded
                    : Icons.check_circle_outline_rounded,
              ),
              Text(
                readiness.dtcCount == 1
                    ? context.tr('dtc_stored_one')
                    : context
                          .tr('dtcs_stored')
                          .replaceAll('{n}', '${readiness.dtcCount}'),
                style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          // Monitor tiles — two per line.
          for (var i = 0; i < monitors.length; i += 2) ...[
            if (i > 0) SizedBox(height: 6.h),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _monitorTile(monitors[i])),
                  SizedBox(width: 6.w),
                  Expanded(
                    child: i + 1 < monitors.length
                        ? _monitorTile(monitors[i + 1])
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// When the codes were last cleared, and a warning when that was only a
  /// short drive ago (a fault may be hidden — common before a sale).
  List<Widget> _clearedRecently() {
    final info = _clearInfo;
    if (info == null || info.isEmpty) return const [];
    final since = [
      if (info.distanceKm != null)
        context.tr('clr_since_km').replaceAll('{n}', '${info.distanceKm}'),
      if (info.warmUps != null)
        context.tr('clr_since_warmups').replaceAll('{n}', '${info.warmUps}'),
    ].join(' · ');
    final milKm = info.milDistanceKm ?? 0;
    final lines = <Widget>[
      if (!info.recentlyCleared && since.isNotEmpty)
        Text(
          context.tr('clr_last').replaceAll('{since}', since),
          key: const Key('clear_info_line'),
          style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
        ),
      if (milKm > 0)
        Text(
          context.tr('clr_mil_km').replaceAll('{n}', '$milKm'),
          style: AppTextStyles.caption.copyWith(
            fontSize: 12.sp,
            color: KitTone.warn.color,
          ),
        ),
    ];
    return [
      if (info.recentlyCleared) ...[
        SizedBox(height: 10.h),
        MergeSemantics(
          child: Container(
            key: const Key('cleared_recently'),
            width: double.infinity,
            padding: EdgeInsets.all(12.r),
            decoration: BoxDecoration(
              color: KitTone.warn.soft,
              borderRadius: BorderRadius.circular(12.r),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.history_toggle_off_rounded,
                  size: 20.r,
                  color: KitTone.warn.color,
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('clr_recent_title'),
                        style: AppTextStyles.label.copyWith(
                          fontWeight: FontWeight.w700,
                          color: KitTone.warn.color,
                        ),
                      ),
                      SizedBox(height: 4.h),
                      Text(
                        context.tr('clr_recent_body').replaceAll('{since}', since),
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 12.sp,
                          height: 1.5,
                          color: AppColors.textLight,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      for (final l in lines) ...[SizedBox(height: 8.h), l],
    ];
  }

  /// "Would it pass an emissions check?" — the answer, why, and what to
  /// do; nothing when the car reported no monitors to judge by.
  List<Widget> _inspectionVerdict(ReadinessResult readiness) {
    final r = InspectionReadiness.of(readiness);
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final names = r.incomplete.map(_monitorLabel).join(isArabic ? '، ' : ', ');
    final (KitTone tone, IconData icon, String title, String sub) =
        switch (r.verdict) {
      InspectionVerdict.unknown => (KitTone.neutral, Icons.help, '', ''),
      InspectionVerdict.milOn => (
          KitTone.crit,
          Icons.cancel_outlined,
          context.tr('insp_mil'),
          context.tr('insp_mil_sub'),
        ),
      InspectionVerdict.notReady => (
          KitTone.warn,
          Icons.hourglass_bottom_rounded,
          context.tr('insp_not_ready'),
          context
              .tr('insp_not_ready_sub')
              .replaceAll('{n}', '${r.incomplete.length}')
              .replaceAll('{names}', names),
        ),
      InspectionVerdict.ready => (
          KitTone.ok,
          Icons.verified_outlined,
          context.tr('insp_ready'),
          r.incomplete.isEmpty
              ? context.tr('insp_ready_sub_all')
              : context.tr('insp_ready_sub_one').replaceAll('{name}', names),
        ),
    };
    if (r.verdict == InspectionVerdict.unknown) return const [];
    return [
      SizedBox(height: 12.h),
      MergeSemantics(
        child: Container(
          key: const Key('inspection_verdict'),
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    KitCaption(context.tr('insp_title')),
                    SizedBox(height: 2.h),
                    Text(
                      title,
                      style: AppTextStyles.label.copyWith(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700,
                        color: tone.color,
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      sub,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12.sp,
                        height: 1.5,
                        color: AppColors.textLight,
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      context.tr('insp_caveat'),
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  Widget _monitorTile(ReadinessMonitor m) {
    final (KitTone tone, String status) = switch (m.status) {
      MonitorStatus.ready => (KitTone.ok, context.tr('monitor_ready')),
      MonitorStatus.notReady => (KitTone.warn, context.tr('monitor_not_ready')),
      MonitorStatus.notApplicable => (
        KitTone.neutral,
        context.tr('monitor_na'),
      ),
    };
    final applicable = m.status != MonitorStatus.notApplicable;
    final dot = applicable ? tone.solid : AppColors.textMuted;
    return MergeSemantics(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 8.h),
        decoration: BoxDecoration(
          color: const Color(0x0AFFFFFF), // white 4%, as the lamp tiles
          borderRadius: BorderRadius.circular(12.r),
        ),
        child: Row(
          children: [
            Container(
              width: 8.r,
              height: 8.r,
              decoration: BoxDecoration(
                color: dot,
                shape: BoxShape.circle,
                boxShadow: applicable
                    ? [BoxShadow(color: dot, blurRadius: 6.r)]
                    : null,
              ),
            ),
            SizedBox(width: 8.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _monitorLabel(m.name),
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: applicable
                          ? AppColors.textLight
                          : AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    status,
                    style: AppTextStyles.caption.copyWith(
                      color: applicable ? tone.color : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilters() {
    // A plain horizontal scroll (not a ListView) so the code list stays the
    // only vertical list on screen. It spans the full screen width and
    // scrolls under the edges; the 20px inset lines the first / last chip up
    // with the cards.
    return SingleChildScrollView(
      key: const Key('dtc_filter_row'),
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Row(
        children: [
          for (var i = 0; i < _filters.length; i++) ...[
            if (i > 0) SizedBox(width: 6.w),
            _FilterChip(
              label: _systemLabel(_filters[i]),
              selected: _filters[i] == _selectedFilter,
              onTap: () => setState(() => _selectedFilter = _filters[i]),
            ),
          ],
        ],
      ),
    );
  }

  void _openDetail(_DtcItem item) {
    Navigator.pushNamed(
      context,
      AppRoutes.codeDetail,
      arguments: {
        'code': item.code,
        'title': item.description,
        'title_ar': item.description,
        'severity': item.severity,
        'system': item.system,
        'system_ar': _systemLabel(item.system),
        'description': item.description,
        'description_ar': item.description,
        'pending': item.isPending,
        if (_makerId != null) 'maker': _makerId,
        if (item.clearedAt != null)
          'cleared_at': item.clearedAt!.toIso8601String(),
        if (item.freezeFrame.isNotEmpty) 'freeze_frame': item.freezeFrame,
      },
    );
  }

  Widget _buildCodeItem(_DtcItem item, int index) {
    final tone = _severityTone(item.severity);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 300 + index * 80),
      builder: (_, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - v)),
          child: child,
        ),
      ),
      child: KitCard(
        onTap: () => _openDetail(item),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.code,
                        textDirection: TextDirection.ltr,
                        style: AppTextStyles.headline.copyWith(fontSize: 18.sp),
                      ),
                      SizedBox(width: 8.w),
                      Flexible(child: KitChip(_systemLabel(item.system))),
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                Flexible(
                  child: KitChip(
                    context.tr('severity_${item.severity}'),
                    tone: tone,
                    icon: _severityIcon(item.severity),
                  ),
                ),
              ],
            ),
            SizedBox(height: 8.h),
            Text(
              item.description,
              style: AppTextStyles.label.copyWith(
                fontSize: 14.sp,
                fontWeight: FontWeight.w400,
                height: 1.5,
                color: AppColors.textSecondary,
              ),
            ),
            if (item.clearedAt != null) ...[
              SizedBox(height: 10.h),
              KitChip(
                context.tr('dtc_returned_chip'),
                tone: KitTone.crit,
                icon: Icons.replay_rounded,
              ),
            ],
            if (item.freezeFrame.isNotEmpty) ...[
              SizedBox(height: 10.h),
              _freezeFrame(item.freezeFrame),
            ],
            SizedBox(height: 10.h),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: KitChip(
                    context.tr(
                      item.isPending ? 'dtc_pending' : 'dtc_confirmed',
                    ),
                    tone: item.isPending ? KitTone.cyan : KitTone.neutral,
                    icon: item.isPending
                        ? Icons.hourglass_top_rounded
                        : Icons.push_pin_outlined,
                  ),
                ),
                SizedBox(width: 8.w),
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          context.tr('view_details'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.label.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppColors.accentCyan,
                          ),
                        ),
                      ),
                      SizedBox(width: 4.w),
                      Icon(
                        Icons.arrow_forward_rounded,
                        color: AppColors.accentCyan,
                        size: 16.r,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Sensor snapshot stored by the ECU when the fault was set (mode 02).
  Widget _freezeFrame(Map<String, String> frame) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(12.r),
      decoration: BoxDecoration(
        color: const Color(0x0AFFFFFF), // white 4%
        borderRadius: BorderRadius.circular(14.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.photo_camera_outlined,
                color: AppColors.accentCyan,
                size: 14.r,
              ),
              SizedBox(width: 6.w),
              Expanded(
                child: Text(
                  context.tr('freeze_frame_title'),
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.accentCyan,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 8.h),
          Wrap(
            spacing: 6.w,
            runSpacing: 6.h,
            children: [
              for (final e in frame.entries)
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 4.h,
                  ),
                  decoration: BoxDecoration(
                    color: KitTone.neutral.soft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text.rich(
                    TextSpan(
                      text: '${_freezeFrameLabel(e.key)}  ',
                      style: AppTextStyles.caption,
                      children: [
                        TextSpan(
                          text: _ltrValue(
                            _freezeFrameValue(e.value),
                            Directionality.of(context),
                          ),
                          style: AppTextStyles.caption.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppColors.textLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildExportBar() {
    return Padding(
      padding: EdgeInsets.fromLTRB(20.w, 4.h, 20.w, 12.h),
      child: Builder(
        builder: (shareContext) => KitButton(
          label: context.tr('export_report'),
          variant: KitButtonVariant.ghost,
          icon: Icons.share_outlined,
          onPressed: () => _exportReport(shareContext),
        ),
      ),
    );
  }

  // ── Clear codes dialog ────────────────────────────────────────────────────

  void _showClearDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: KitColors.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: const BorderSide(color: KitColors.line),
        ),
        icon: const KitIconBadge(
          Icons.delete_sweep_outlined,
          tone: KitTone.crit,
          size: 48,
        ),
        title: Text(
          context.tr('clear_codes'),
          textAlign: TextAlign.center,
          style: AppTextStyles.title,
        ),
        content: Text(
          context.tr('clear_codes_content'),
          textAlign: TextAlign.center,
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
        actionsPadding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
        actions: [
          Row(
            children: [
              Expanded(
                child: KitButton(
                  label: context.tr('cancel'),
                  variant: KitButtonVariant.raised,
                  compact: true,
                  onPressed: () => Navigator.pop(dialogContext),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: KitButton(
                  label: context.tr('clear'),
                  variant: KitButtonVariant.orange,
                  compact: true,
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    _clearCodes();
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Local pieces ──────────────────────────────────────────────────────────────

/// 44px round icon button on the card color (back / rescan / clear).
class _TopBarButton extends StatelessWidget {
  const _TopBarButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 22.r),
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: AppColors.accentCyan,
        disabledForegroundColor: AppColors.textMuted,
        backgroundColor: KitColors.card,
        minimumSize: const Size.square(44),
        side: const BorderSide(color: KitColors.line),
      ),
    );
  }
}

/// System filter: cyan pill when selected, grey otherwise, on a 44px-high
/// touch target.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = selected ? KitTone.cyan : KitTone.neutral;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 7.h),
              decoration: BoxDecoration(
                color: tone.soft,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: selected
                      ? AppColors.accentCyan.withValues(alpha: 0.35)
                      : Colors.transparent,
                ),
              ),
              child: Text(
                label,
                style: AppTextStyles.label.copyWith(
                  fontWeight: FontWeight.w600,
                  color: selected ? tone.color : AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Centered icon + title + message + action, for the not-connected and
/// error states.
class _StateView extends StatelessWidget {
  const _StateView({
    required this.icon,
    required this.tone,
    required this.title,
    this.message,
    required this.action,
  });

  final IconData icon;
  final KitTone tone;
  final String title;
  final String? message;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 12.h),
        child: KitCard(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 28.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              KitIconBadge(icon, tone: tone, size: 64, bordered: true),
              SizedBox(height: 16.h),
              Text(
                title,
                textAlign: TextAlign.center,
                style: AppTextStyles.title,
              ),
              if (message != null) ...[
                SizedBox(height: 6.h),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.label.copyWith(
                    fontWeight: FontWeight.w400,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
              SizedBox(height: 20.h),
              action,
            ],
          ),
        ),
      ),
    );
  }
}
