import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/alert_service.dart';
import '../../../../../core/services/dtc_repository.dart';
import '../../../../../core/services/maintenance_service.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/services/trip_service.dart';
import '../../../../../core/services/vin_decoder.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import '../aiMechanicScreen/module_chat.dart';
import '../diagnosticCodesScreen/open_code_detail.dart';
import '../moduleDetailScreen/module_detail_screen.dart';
import 'all_faults_screen.dart';
import 'obd_gauge.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _selectedIndex = 0;
  DateTime? _lastBackPressTime;
  bool _scanningDtcs = false;
  final _dtcRepo = DtcRepository();

  // Sensor-threshold warnings updated in real-time from live OBD data.
  final Map<String, bool> _sensorWarnings = {};
  StreamSubscription<OBDLiveData>? _liveWarningSub;

  // Trip computer
  StreamSubscription<OBDLiveData>? _tripSub;

  // VIN
  String? _vin;

  /// The car was asked for its VIN and gave none — Gulf-market cars often
  /// lack mode 09. The maker is then the driver's to choose.
  bool _vinMissing = false;
  Map<String, String> _vinInfo = {};

  // In-app alert overlay
  OBDAlert? _activeAlert;
  StreamSubscription<OBDAlert>? _alertSub;

  // Link state: a mid-session Bluetooth drop must flip the header to the
  // "not connected" banner instead of leaving stale live data on screen.
  StreamSubscription<OBDConnectionState>? _connSub;

  // Bumped on every successful (re)connect, so returning from the adapter
  // screen can tell a new link (restart the session) from the same one.
  int _connectEpoch = 0;

  // Fault codes from the last scan: confirmed (mode 03) and pending (mode
  // 07, '~'-prefixed). The health card counts codes, not lit lamps.
  int _confirmedDtcs = 0;
  int _pendingDtcs = 0;

  // The codes those two count, as the scan returned them ('~' = pending):
  // what the fault line opens.
  List<String> _engineCodes = const [];

  // Fault codes of the modules a standard scan can't reach (ABS, airbag…),
  // read per module once the VIN says whose addresses to use. A module
  // missing here was not read: its lamp stays "N/A".
  Map<VehicleModule, ModuleScanResult> _modules = {};
  bool _scanningModules = false;

  // MIL (Check Engine Lamp) hardware status from mode-01 readiness monitors.
  bool _milOn = false;

  // Compression-ignition engine (readiness PID 0101): diesels have no
  // throttle plate, timing advance, fuel trims or narrow-band O2, so the
  // live grid shows pedal / rail pressure instead of tiles stuck at '--'.
  bool _isDiesel = false;

  // Tracks how many km of the current trip have already been committed to
  // MaintenanceService — prevents double-counting across commits.
  double _committedKm = 0;

  List<Map<String, dynamic>> warningLights = [
    {'label': 'check_engine', 'active': false, 'codes': <String>[]},
    {'label': 'battery',      'active': false, 'codes': <String>[]},
    {'label': 'oil',          'active': false, 'codes': <String>[]},
    {'label': 'abs',           'active': false, 'codes': <String>[]},
    {'label': 'airbag',       'active': false, 'codes': <String>[]},
    {'label': 'temp',          'active': false, 'codes': <String>[]},
    {'label': 'fuel',           'active': false, 'codes': <String>[]},
    {'label': 'exhaust',        'active': false, 'codes': <String>[]},
    {'label': 'transmission',  'active': false, 'codes': <String>[]},
    {'label': 'misfire',        'active': false, 'codes': <String>[]},
    {'label': 'o2_sensor',     'active': false, 'codes': <String>[]},
    {'label': 'fuel_trim',     'active': false, 'codes': <String>[]},
    {'label': 'injector',      'active': false, 'codes': <String>[]},
    {'label': 'maf_sensor',     'active': false, 'codes': <String>[]},
    {'label': 'network',          'active': false, 'codes': <String>[]},
    {'label': 'service',          'active': false, 'codes': <String>[]},
    {'label': 'traction',         'active': false, 'codes': <String>[]},
    {'label': 'steering',         'active': false, 'codes': <String>[]},
    {'label': 'egr',              'active': false, 'codes': <String>[]},
    {'label': 'throttle',         'active': false, 'codes': <String>[]},
    {'label': 'fuel_pressure',   'active': false, 'codes': <String>[]},
    {'label': 'mil',             'active': false, 'codes': <String>[]},
    {'label': 'body',            'active': false, 'codes': <String>[]},
  ];

  @override
  void initState() {
    super.initState();
    MaintenanceService.instance.load();
    _startPollingIfConnected();
    _connSub = OBDService.instance.connectionStateStream.listen((s) {
      if (s == OBDConnectionState.connected) _connectEpoch++;
      if (mounted) setState(() {});
    });
  }

  /// Opens the adapter screen (connect / switch / disconnect) and re-syncs
  /// the dashboard with whatever link the user left behind.
  void _openConnectionScreen() {
    final wasConnected = OBDService.instance.isInitialized;
    final epoch = _connectEpoch;
    Navigator.pushNamed(context, AppRoutes.connectionscreen).then((_) {
      if (!mounted) return;
      final connected = OBDService.instance.isInitialized;
      if (connected && (!wasConnected || epoch != _connectEpoch)) {
        // New link (first connect, reconnect or another adapter): start a
        // fresh session — polling, DTC/readiness scan, VIN, trip, alerts.
        _startPollingIfConnected();
      } else if (connected) {
        // Same link: just make sure live polling is running.
        OBDService.instance.startPolling();
        // A discovery sweep there may have found this car's modules.
        if (_modules.isEmpty) _scanModules();
      }
      setState(() {});
    });
  }

  // The dashboard's route animation for "covered by another route". When
  // the route on top is popped it settles back to dismissed, and the
  // dashboard rebuilds so whatever that screen changed (maintenance items →
  // the due banner and service lamp) shows even with no live data arriving
  // to trigger a rebuild — however that screen was opened.
  Animation<double>? _coverAnimation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cover = ModalRoute.of(context)?.secondaryAnimation;
    if (cover != _coverAnimation) {
      _coverAnimation?.removeStatusListener(_onCoverStatus);
      _coverAnimation = cover?..addStatusListener(_onCoverStatus);
    }
  }

  void _onCoverStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) setState(() {});
  }

  void _startPollingIfConnected() {
    if (OBDService.instance.isInitialized) {
      _modules = {}; // possibly another car
      OBDService.instance.startPolling();
      _fetchDtcsAndUpdateLights();
      _subscribeSensorThresholds();
      _startTripTracking();
      _fetchVin();
      _startAlerts();
    }
  }

  void _startAlerts() {
    AlertService.instance.startMonitoring();
    _alertSub?.cancel();
    _alertSub = AlertService.instance.alerts.listen((alert) {
      if (!mounted) return;
      setState(() => _activeAlert = alert);
      // Auto-dismiss warning alerts after 6 s; critical stay until tapped.
      if (alert.severity == AlertSeverity.warning) {
        Future.delayed(const Duration(seconds: 6), () {
          if (mounted && _activeAlert?.id == alert.id) {
            setState(() => _activeAlert = null);
          }
        });
      }
    });
  }

  // ── Trip computer ──────────────────────────────────────────────────────────

  void _startTripTracking() {
    TripService.instance.start();
    _committedKm = 0;
    _tripSub?.cancel();
    _tripSub = OBDService.instance.liveDataStream.listen((d) {
      TripService.instance.addSample(d);
      // Commit to maintenance odometer every 1 km so it survives app crashes.
      final uncommitted = TripService.instance.distanceKm - _committedKm;
      if (uncommitted >= 1.0) {
        MaintenanceService.instance.addMileage(uncommitted);
        _committedKm = TripService.instance.distanceKm;
      }
      if (mounted) setState(() {});
    });
  }

  // ── VIN ────────────────────────────────────────────────────────────────────

  Future<void> _fetchVin() async {
    final vin = await OBDService.instance.getVin();
    if (!mounted) return;
    if (vin == null) {
      // No VIN, no maker: say so and let the driver pick it, rather than
      // leave the airbag and ABS lamps silently unread.
      await OBDService.instance.loadChosenProfile();
      if (!mounted) return;
      setState(() => _vinMissing = true);
      _scanModules();
      return;
    }
    setState(() {
      _vin = vin;
      _vinMissing = false;
      _vinInfo = VinDecoder.decode(vin);
    });
    _scanModules();
  }

  /// Lets the driver say which maker this car is, when it gives no VIN.
  Future<void> _chooseMaker() async {
    final picked = await showModalBottomSheet<VehicleProfile?>(
      context: context,
      backgroundColor: KitColors.screen,
      isScrollControlled: true,
      builder: (sheetCtx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.symmetric(vertical: 12.h),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 8.h),
              child: Text(
                sheetCtx.tr('maker_pick_title'),
                style: AppTextStyles.title,
              ),
            ),
            for (final p in VehicleProfile.all)
              ListTile(
                title: Text(p.label, style: AppTextStyles.label),
                trailing: OBDService.instance.chosenProfile == p
                    ? Icon(Icons.check_rounded, color: AppColors.accentCyan)
                    : null,
                onTap: () => Navigator.pop(sheetCtx, p),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await OBDService.instance.chooseProfile(picked);
    if (!mounted) return;
    setState(() => _modules = {});
    _scanModules();
  }

  /// The VIN was read but nothing is known about where this maker keeps
  /// its modules. A discovery sweep of the car can find out — except on GM,
  /// whose modules sit where the sweep must not go.
  bool get _modulesUnknown =>
      _vin != null &&
      OBDService.instance.isInitialized &&
      OBDService.instance.profileFor(_vin) == null &&
      !VehicleProfile.isGmVin(_vin);

  Widget _buildFindModulesCard() => _noticeCard(
    key: const ValueKey('dash_find_modules'),
    icon: Icons.travel_explore_rounded,
    text: context.tr('modules_unknown'),
    onTap: _openConnectionScreen,
  );

  Widget _noticeCard({
    required Key key,
    required IconData icon,
    required String text,
    VoidCallback? onTap,
  }) {
    const tone = KitTone.warn;
    return KitCard(
      key: key,
      accent: tone.solid,
      color: Color.alphaBlend(tone.soft, KitColors.card),
      onTap: onTap,
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      child: Row(
        children: [
          Icon(icon, color: tone.color, size: 20.r),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.label.copyWith(
                fontWeight: FontWeight.w600,
                color: tone.color,
              ),
            ),
          ),
          if (onTap != null)
            Icon(Icons.chevron_right_rounded, color: tone.color, size: 20.r),
        ],
      ),
    );
  }

  Widget _buildMakerCard() {
    final chosen = OBDService.instance.chosenProfile;
    final tone = chosen == null ? KitTone.warn : KitTone.cyan;
    return KitCard(
      accent: tone.solid,
      color: Color.alphaBlend(tone.soft, KitColors.card),
      onTap: _chooseMaker,
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      child: Row(
        children: [
          Icon(Icons.directions_car_outlined, color: tone.color, size: 20.r),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              chosen == null
                  ? context.tr('maker_unknown')
                  : context
                        .tr('maker_chosen')
                        .replaceAll('{maker}', chosen.label),
              style: AppTextStyles.label.copyWith(
                fontWeight: FontWeight.w600,
                color: tone.color,
              ),
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: tone.color, size: 20.r),
        ],
      ),
    );
  }

  /// Reads the ABS / airbag / steering / body modules' own fault codes, for
  /// makers with a [VehicleProfile]. Needs the VIN; a no-op without one.
  Future<void> _scanModules() async {
    final vin = _vin;
    if (OBDService.instance.profileFor(vin) == null || _scanningModules) {
      return;
    }
    if (!OBDService.instance.isInitialized) return;
    _scanningModules = true;
    try {
      final results = await OBDService.instance.scanModules(vin);
      if (!mounted) return;
      setState(() => _modules = {for (final r in results) r.module: r});
    } finally {
      _scanningModules = false;
    }
  }

  void _subscribeSensorThresholds() {
    _liveWarningSub?.cancel();
    _liveWarningSub = OBDService.instance.liveDataStream.listen((d) {
      if (!mounted) return;
      setState(() {
        // Temp: warn if coolant ≥ 105 °C (overheating).
        _sensorWarnings['temp']         = d.coolantTempC   != null && d.coolantTempC!   >= 105;
        // Fuel: warn if fuel level ≤ 10 %.
        _sensorWarnings['fuel']         = d.fuelLevelPct   != null && d.fuelLevelPct!   <= 10;
        // Battery: warn if system voltage < 11.5 V (charging / battery fault).
        _sensorWarnings['battery']      = d.batteryVoltage != null && d.batteryVoltage! < 11.5;
        // Oil: warn if oil temperature > 130 °C (oil degrading / overheating).
        _sensorWarnings['oil']          = d.oilTempC       != null && d.oilTempC!       > 130;
        // Check engine is not driven from live values: it mirrors the car's
        // own lamp (MIL on, or a confirmed P-code — see
        // [_fetchDtcsAndUpdateLights]). High revs, hot intake air or knock
        // retard are driving conditions, not stored faults, and a lamp
        // latched by one of them stayed lit next to "0 codes".
        // Fuel trim: severe deviation > ±25 % indicates rich/lean fault.
        _sensorWarnings['fuel_trim'] =
            (d.fuelTrimShortPct != null && d.fuelTrimShortPct!.abs() > 25) ||
            (d.fuelTrimLongPct  != null && d.fuelTrimLongPct!.abs()  > 25) ||
            (d.fuelTrimShortB2  != null && d.fuelTrimShortB2!.abs()  > 25) ||
            (d.fuelTrimLongB2   != null && d.fuelTrimLongB2!.abs()   > 25);
        // Service: mirror the maintenance-due flag into sensor warnings.
        _sensorWarnings['service'] = MaintenanceService.instance.dueCount > 0;
        // Throttle: stuck open if > 90 % at idle (RPM < 1000).
        _sensorWarnings['throttle'] = d.throttlePct != null &&
            d.throttlePct! > 90 &&
            d.rpm != null && d.rpm! < 1000;
        // The MAF lamp isn't driven from live values either: manifold
        // pressure above 200 kPa is ordinary boost on a turbo engine, says
        // nothing about the air-flow sensor, and used to latch the lamp. It
        // lights for the sensor's own codes (P010x).
        // MIL: reflect hardware lamp status fetched from readiness monitors.
        _sensorWarnings['mil'] = _milOn;
      });
    });
  }

  Future<void> _fetchDtcsAndUpdateLights() async {
    if (!OBDService.instance.isInitialized) return;
    if (!mounted) return;
    setState(() => _scanningDtcs = true);

    final rawCodes = await OBDService.instance.getDtcs();
    if (!mounted) return;

    // Fetch MIL (Check Engine Lamp) hardware state from mode-01 readiness byte.
    final readiness = await OBDService.instance.getReadinessMonitors();
    if (!mounted) return;
    setState(() {
      _milOn = readiness.milOn;
      _isDiesel = readiness.compressionIgnition;
    });

    // Strip the '~' pending prefix so matching works the same for both
    // confirmed (mode 03) and pending (mode 07) codes.
    final codes = rawCodes.map((c) => c.startsWith('~') ? c.substring(1) : c).toList();
    final pendingCount = rawCodes.where((c) => c.startsWith('~')).length;

    List<String> codesFor(bool Function(String) test) =>
        codes.where(test).toList();

    // Prefixes owned by specific lights — excluded from the generic check-engine list.
    const specificPrefixes = [
      'P056', 'P057', 'P115',                        // battery
      'P052', 'P053',                                 // oil
      'P011', 'P012', 'P025',                        // temp
      'P008', 'P009', 'P046',                        // fuel
      'P042', 'P043', 'P044', 'P045',                // exhaust
      'P07', 'P08',                                   // transmission
      'P030', 'P032', 'P033', 'P034', 'P035',        // misfire / ignition
      'P013', 'P014', 'P015', 'P016',                // o2_sensor
      'P017', 'P018',                                 // fuel_trim
      'P020', 'P021',                                 // injector
      'P010',                                         // maf_sensor
      'P040', 'P041',                                 // egr
      'P21',                                          // throttle / TAC
      'P022', 'P023', 'P024',                        // fuel_pressure
    ];
    bool isSpecific(String c) =>
        _matchPrefix(c, specificPrefixes) || c.startsWith('U');

    // C-code helpers. Only SAE-generic chassis codes (C0xxx) have a fixed
    // meaning; C1xxx/C2xxx are manufacturer-specific (Chery C1201 is an ABS
    // valve, others use C12xx for anything), so they light no subsystem lamp
    // — they still count as fault codes on the health card.
    //   C00xx          ABS / wheel-speed
    //   C01xx          traction / ESC (except the steering-angle codes)
    //   C0190–C0195    steering-angle sensor (C0196–C0199 are yaw rate → ESC)
    //   C0350–C0377    EPS solenoid, steering position / torque, EPS motor
    //                  (C0379 is a drive-shaft speed sensor)
    //   C0450          steering-assist actuator (C0455–C0478 are brake
    //                  fluid / pad wear / suspension / roll control)
    //   C0710          steering position signal
    // Ranges follow the bundled DTC descriptions the user reads, so the lamp
    // never contradicts the code's own text.
    bool isSteeringCode(String c) {
      if (c.length != 5 || !c.startsWith('C0')) return false;
      final n = int.tryParse(c.substring(2), radix: 16);
      if (n == null) return false;
      return (n >= 0x190 && n <= 0x195) ||
          (n >= 0x350 && n <= 0x377) ||
          n == 0x450 ||
          n == 0x710;
    }
    bool isAbsCode(String c)      => c.startsWith('C00');
    bool isTractionCode(String c) => c.startsWith('C01') && !isSteeringCode(c);

    // Check engine mirrors what the driver sees on the cluster: it is lit
    // whenever the ECU reports the MIL on or stores any confirmed P-code —
    // never "OK" next to a lit MIL / Exhaust lamp. Its sheet lists the
    // residual P-codes no dedicated lamp shows; when every P-code has its
    // own lamp it lists all confirmed P-codes (and, with the MIL on but no
    // P-code, every confirmed code) so tapping it still explains the lamp.
    final residualP =
        codesFor((c) => c.startsWith('P') && !isSpecific(c));
    final confirmedCodes =
        rawCodes.where((c) => !c.startsWith('~')).toList();
    final confirmedP =
        confirmedCodes.where((c) => c.startsWith('P')).toList();
    final checkEngineCodes = residualP.isNotEmpty
        ? residualP
        : confirmedP.isNotEmpty
        ? confirmedP
        : readiness.milOn
        ? confirmedCodes
        : <String>[];
    final checkEngineActive =
        residualP.isNotEmpty || confirmedP.isNotEmpty || readiness.milOn;

    setState(() {
      _scanningDtcs = false;
      _confirmedDtcs = codes.length - pendingCount;
      _pendingDtcs = pendingCount;
      _engineCodes = rawCodes;
      warningLights = [
        // Check engine: MIL on or any confirmed P-code (see above).
        {'label': 'check_engine',
          'codes': checkEngineCodes,
          'active': checkEngineActive},
        {'label': 'battery',
          'codes': codesFor((c) => _matchPrefix(c, ['P056', 'P057', 'P115'])),
          'active': codes.any((c) => _matchPrefix(c, ['P056', 'P057', 'P115']))},
        {'label': 'oil',
          'codes': codesFor((c) => _matchPrefix(c, ['P052', 'P053'])),
          'active': codes.any((c) => _matchPrefix(c, ['P052', 'P053']))},
        {'label': 'abs',
          'codes': codesFor(isAbsCode),
          'active': codes.any(isAbsCode)},
        {'label': 'airbag',
          'codes': codesFor((c) => c.startsWith('B00')),
          'active': codes.any((c) => c.startsWith('B00'))},
        {'label': 'temp',
          'codes': codesFor((c) => _matchPrefix(c, ['P011', 'P012', 'P025'])),
          'active': codes.any((c) => _matchPrefix(c, ['P011', 'P012', 'P025']))},
        {'label': 'fuel',
          'codes': codesFor((c) => _matchPrefix(c, ['P008', 'P009', 'P046'])),
          'active': codes.any((c) => _matchPrefix(c, ['P008', 'P009', 'P046']))},
        {'label': 'exhaust',
          'codes': codesFor((c) => _matchPrefix(c, ['P042', 'P043', 'P044', 'P045'])),
          'active': codes.any((c) => _matchPrefix(c, ['P042', 'P043', 'P044', 'P045']))},
        {'label': 'transmission',
          'codes': codesFor((c) => _matchPrefix(c, ['P07', 'P08'])),
          'active': codes.any((c) => _matchPrefix(c, ['P07', 'P08']))},
        {'label': 'misfire',
          'codes': codesFor((c) => _matchPrefix(c, ['P030', 'P032', 'P033', 'P034', 'P035'])),
          'active': codes.any((c) => _matchPrefix(c, ['P030', 'P032', 'P033', 'P034', 'P035']))},
        {'label': 'o2_sensor',
          'codes': codesFor((c) => _matchPrefix(c, ['P013', 'P014', 'P015', 'P016'])),
          'active': codes.any((c) => _matchPrefix(c, ['P013', 'P014', 'P015', 'P016']))},
        {'label': 'fuel_trim',
          'codes': codesFor((c) => _matchPrefix(c, ['P017', 'P018'])),
          'active': codes.any((c) => _matchPrefix(c, ['P017', 'P018']))},
        {'label': 'injector',
          'codes': codesFor((c) => _matchPrefix(c, ['P020', 'P021'])),
          'active': codes.any((c) => _matchPrefix(c, ['P020', 'P021']))},
        {'label': 'maf_sensor',
          'codes': codesFor((c) => _matchPrefix(c, ['P010'])),
          'active': codes.any((c) => _matchPrefix(c, ['P010']))},
        {'label': 'network',
          'codes': codesFor((c) => c.startsWith('U')),
          'active': codes.any((c) => c.startsWith('U'))},
        {'label': 'service',
          'codes': <String>[],
          'active': MaintenanceService.instance.dueCount > 0},
        {'label': 'traction',
          'codes': codesFor(isTractionCode),
          'active': codes.any(isTractionCode)},
        {'label': 'steering',
          'codes': codesFor(isSteeringCode),
          'active': codes.any(isSteeringCode)},
        {'label': 'egr',
          'codes': codesFor((c) => _matchPrefix(c, ['P040', 'P041'])),
          'active': codes.any((c) => _matchPrefix(c, ['P040', 'P041']))},
        {'label': 'throttle',
          'codes': codesFor((c) => _matchPrefix(c, ['P21'])),
          'active': codes.any((c) => _matchPrefix(c, ['P21']))},
        {'label': 'fuel_pressure',
          'codes': codesFor((c) => _matchPrefix(c, ['P022', 'P023', 'P024'])),
          'active': codes.any((c) => _matchPrefix(c, ['P022', 'P023', 'P024']))},
        {'label': 'mil',
          'codes': <String>[],
          'active': readiness.milOn},
        {'label': 'body',
          'codes': codesFor((c) => c.startsWith('B') && !c.startsWith('B00')),
          'active': codes.any((c) => c.startsWith('B') && !c.startsWith('B00'))},
      ];
    });
  }

  /// Lamps whose codes live in modules a standard OBD-II scan (modes 03/07,
  /// answered by the engine / transmission computers) does not reach. They
  /// light up when the engine computer happens to report one of their codes;
  /// otherwise they show "N/A" — never a plain "off" that reads as OK.
  static const Set<String> _notStandardObdLamps = {
    'airbag',
    'abs',
    'traction',
    'steering',
    'body',
  };

  /// The module whose own fault list backs a lamp, when it could be read.
  /// Traction / ESC usually lives in the ABS module, but its lamp is not
  /// claimed here: which of that module's maker-specific codes are ESC
  /// faults can't be told, and they already show under ABS.
  static const Map<String, VehicleModule> _lampModules = {
    'abs': VehicleModule.abs,
    'airbag': VehicleModule.airbag,
    'steering': VehicleModule.steering,
    'body': VehicleModule.body,
    // The gearbox computer, where the code behind a bare P0700 lives.
    'transmission': VehicleModule.transmission,
  };

  /// A second module whose codes also belong to a lamp: on BMW the central
  /// crash sensor (ICM) keeps airbag faults of its own. Its codes show and
  /// clear with the lamp's main module, and its deep check is read below
  /// the main one's.
  static const Map<String, VehicleModule> _lampExtraModules = {
    'airbag': VehicleModule.crashSensor,
  };

  /// Codes read from modules (pending ones without their '~'), connected
  /// only.
  List<String> _moduleCodes(VehicleModule? module) {
    if (!OBDService.instance.isInitialized) return const [];
    return [
      for (final c in _modules[module]?.dtcs ?? const <String>[])
        c.startsWith('~') ? c.substring(1) : c,
    ];
  }

  int _moduleDtcCount({required bool pending}) {
    if (!OBDService.instance.isInitialized) return 0;
    return _modules.values
        .expand((m) => m.dtcs)
        .where((c) => c.startsWith('~') == pending)
        .length;
  }

  bool _matchPrefix(String code, List<String> prefixes) =>
      prefixes.any((p) => code.startsWith(p));

  @override
  void dispose() {
    // Flush any sub-1 km remainder before the trip is destroyed.
    final remaining = TripService.instance.distanceKm - _committedKm;
    if (remaining > 0.01) {
      MaintenanceService.instance.addMileage(remaining);
    }
    OBDService.instance.stopPolling();
    TripService.instance.stop();
    AlertService.instance.stopMonitoring();
    _liveWarningSub?.cancel();
    _tripSub?.cancel();
    _alertSub?.cancel();
    _connSub?.cancel();
    _coverAnimation?.removeStatusListener(_onCoverStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The service hub pushes the dashboard ("You can switch between services
    // anytime"), so Back returns there — and disposing the dashboard stops
    // live polling while keeping the adapter link. Only when the dashboard
    // is the root route does Back mean "exit the app" (double-press).
    return PopScope(
      canPop: Navigator.canPop(context),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final now = DateTime.now();
        if (_lastBackPressTime != null &&
            now.difference(_lastBackPressTime!) < const Duration(seconds: 2)) {
          SystemNavigator.pop();
        } else {
          _lastBackPressTime = now;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.tr('press_back_to_exit')),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      },
      child: Scaffold(
        backgroundColor: KitColors.screen,
        body: Stack(
          children: [
            KitBackground(
              child: SafeArea(
                child: Column(
                  children: [
                    _buildHeader(),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 32.h),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_vin != null) ...[
                              _buildVinCard(),
                              SizedBox(height: 12.h),
                              if (_modulesUnknown) ...[
                                _buildFindModulesCard(),
                                SizedBox(height: 12.h),
                              ],
                            ] else if (_vinMissing) ...[
                              _buildMakerCard(),
                              SizedBox(height: 12.h),
                            ],
                            if (MaintenanceService.instance.dueCount > 0) ...[
                              _buildMaintenanceAlert(),
                              SizedBox(height: 12.h),
                            ],
                            if (!OBDService.instance.sharesStandardObd) ...[
                              _noticeCard(
                                key: const ValueKey('dash_modules_only'),
                                icon: Icons.electric_car_rounded,
                                text: context.tr('dash_modules_only'),
                              ),
                              SizedBox(height: 12.h),
                            ],
                            _buildHealthCard(),
                            SizedBox(height: 20.h),
                            _buildLiveDataSection(),
                            SizedBox(height: 12.h),
                            _buildWarningLightsSection(),
                            SizedBox(height: 16.h),
                            _buildQuickScanButton(),
                            if (TripService.instance.isRunning) ...[
                              SizedBox(height: 24.h),
                              _buildTripCard(),
                            ],
                            SizedBox(height: 24.h),
                            _buildPrePurchaseCard(),
                            SizedBox(height: 12.h),
                            _buildEngineHealthCard(),
                            SizedBox(height: 12.h),
                            _buildMaintenanceCard(),
                            SizedBox(height: 12.h),
                            _buildVideoTutorialsCard(),
                            SizedBox(height: 24.h),
                            _buildRecentScansSection(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // ── In-app alert overlay ────────────────────────────────────
            if (_activeAlert != null) _buildAlertOverlay(_activeAlert!),
          ],
        ),
        bottomNavigationBar: _buildBottomNavBar(),
      ),
    );
  }

  /// Section title (the design's ".s-h"): bold title, optional trailing
  /// widget. The title [Text] sits directly in an [Expanded] in the [Row].
  Widget _sectionTitle(String title, {Widget? trailing, double size = 18}) {
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.title.copyWith(fontSize: size.sp),
            ),
          ),
        ),
        if (trailing != null) ...[SizedBox(width: 8.w), trailing],
      ],
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────

  Widget _buildHeader() {
    final isConnected = OBDService.instance.isInitialized;
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 12.h),
      child: isConnected ? _buildConnectedHeader() : _buildDisconnectedHeader(),
    );
  }

  Widget _screenTitle() => Semantics(
    header: true,
    child: Text(
      context.tr('vehicle_health'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.headline.copyWith(fontSize: 22.sp),
    ),
  );

  // The whole header (title, "Connected" chip, adapter line) opens the
  // adapter screen, the only place to disconnect or switch adapters.
  Widget _buildConnectedHeader() {
    final adapter =
        OBDService.instance.connectedDeviceName ?? context.tr('dash_adapter');
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _openConnectionScreen,
        borderRadius: BorderRadius.circular(14.r),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 4.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(child: _screenTitle()),
                  SizedBox(width: 8.w),
                  KitChip(context.tr('connected'), tone: KitTone.ok),
                ],
              ),
              SizedBox(height: 4.h),
              Row(
                children: [
                  Icon(
                    Icons.bluetooth_rounded,
                    color: AppColors.accentCyan,
                    size: 14.r,
                  ),
                  SizedBox(width: 4.w),
                  Flexible(
                    child: Text(
                      adapter,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.label.copyWith(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6.w),
                    child: Text('·', style: AppTextStyles.caption),
                  ),
                  Flexible(
                    child: Text(
                      context.tr('dash_manage_adapter'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textSecondary,
                    size: 16.r,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDisconnectedHeader() {
    const tone = KitTone.orange;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: _screenTitle()),
            SizedBox(width: 8.w),
            KitChip(
              context.tr('disconnected'),
              icon: Icons.bluetooth_disabled_rounded,
            ),
          ],
        ),
        SizedBox(height: 12.h),
        KitCard(
          accent: tone.solid,
          color: Color.alphaBlend(
            AppColors.accentOrange.withValues(alpha: 0.06),
            KitColors.card,
          ),
          onTap: _openConnectionScreen,
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
          child: Row(
            children: [
              KitIconBadge(Icons.bluetooth_disabled_rounded, tone: tone),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('obd_not_connected'),
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tone.color,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      context.tr('tap_to_connect'),
                      style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 8.w),
              Icon(
                Icons.chevron_right_rounded,
                color: tone.color,
                size: 22.r,
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Health score helpers ──────────────────────────────────────────────────

  /// 0–100 score from the number of problems: lit DTC lamps or confirmed
  /// codes, whichever is larger (manufacturer-specific codes light no lamp
  /// but are still faults).
  int get _healthScore {
    final lamps = warningLights.where((l) => l['active'] == true).length;
    final confirmed = _confirmedDtcs + _moduleDtcCount(pending: false);
    final active = lamps > confirmed ? lamps : confirmed;
    if (active == 0) return 100;
    if (active == 1) return 80;
    if (active == 2) return 60;
    if (active <= 4) return 40;
    return 20;
  }

  String get _healthLabel {
    final s = _healthScore;
    if (s >= 90) return context.tr('dash_health_excellent');
    if (s >= 70) return context.tr('dash_health_good');
    if (s >= 50) return context.tr('dash_health_fair');
    if (s >= 30) return context.tr('dash_health_poor');
    return context.tr('dash_health_critical');
  }

  KitTone get _healthTone {
    final s = _healthScore;
    if (s >= 90) return KitTone.ok;
    if (s >= 70) return KitTone.cyan;
    if (s >= 50) return KitTone.warn;
    if (s >= 30) return KitTone.orange;
    return KitTone.crit;
  }

  // ── Alert overlay ─────────────────────────────────────────────────────────

  Widget _buildAlertOverlay(OBDAlert alert) {
    final isCritical = alert.severity == AlertSeverity.critical;
    final tone = isCritical ? KitTone.crit : KitTone.orange;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: GestureDetector(
          onTap: () => setState(() => _activeAlert = null),
          child: Container(
            margin: EdgeInsets.all(12.r),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20.r),
              boxShadow: [
                BoxShadow(
                  color: tone.solid.withValues(alpha: 0.35),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Semantics(
              liveRegion: true,
              child: KitCard(
                accent: tone.solid,
                color: Color.alphaBlend(tone.soft, KitColors.card),
                padding: EdgeInsetsDirectional.fromSTEB(14.w, 12.h, 4.w, 12.h),
                child: Row(
                  children: [
                    KitIconBadge(
                      isCritical ? Icons.warning_rounded : Icons.info_rounded,
                      tone: tone,
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            alert.title,
                            style: AppTextStyles.body.copyWith(
                              fontWeight: FontWeight.w700,
                              color: tone.color,
                            ),
                          ),
                          SizedBox(height: 2.h),
                          Text(
                            alert.message,
                            style: AppTextStyles.label.copyWith(
                              fontWeight: FontWeight.w400,
                              color: AppColors.textLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(() => _activeAlert = null),
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      icon: Icon(
                        Icons.close_rounded,
                        color: AppColors.textSecondary,
                        size: 20.r,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── VIN card ──────────────────────────────────────────────────────────────

  Widget _buildVinCard() {
    // VinDecoder reports undeterminable fields as VinDecoder.unknown.
    String field(String key, String unknownKey) {
      final value = _vinInfo[key] ?? '';
      return value == VinDecoder.unknown ? context.tr(unknownKey) : value;
    }
    final manufacturer = field('manufacturer', 'vin_unknown');
    final year         = field('year', 'vin_year_unknown');
    final country      = _localizedCountry(field('country', 'vin_unknown'));
    return KitCard(
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      child: Row(
        children: [
          const KitIconBadge(Icons.directions_car_filled_rounded),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  manufacturer.isNotEmpty ? '$manufacturer  •  $year' : _vin ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (country.isNotEmpty) ...[
                  SizedBox(height: 2.h),
                  Text(
                    '$country  •  VIN: $_vin',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// VinDecoder's English country name, in Arabic when the UI is Arabic
  /// (falls back to the English name for countries not listed).
  String _localizedCountry(String country) {
    if (Localizations.localeOf(context).languageCode != 'ar') return country;
    return _arCountryNames[country] ?? country;
  }

  // ── Maintenance alert ─────────────────────────────────────────────────────

  Widget _buildMaintenanceAlert() {
    final count = MaintenanceService.instance.dueCount;
    const tone = KitTone.warn;
    return KitCard(
      accent: tone.solid,
      color: Color.alphaBlend(tone.soft, KitColors.card),
      onTap: () => Navigator.pushNamed(context, AppRoutes.maintenance),
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
      child: Row(
        children: [
          Icon(Icons.build_outlined, color: tone.color, size: 20.r),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              context
                  .tr(count == 1
                      ? 'dash_maintenance_due_one'
                      : 'dash_maintenance_due_many')
                  .replaceAll('{n}', '$count'),
              style: AppTextStyles.label.copyWith(
                fontWeight: FontWeight.w600,
                color: tone.color,
              ),
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: tone.color, size: 20.r),
        ],
      ),
    );
  }

  // ── Trip computer card ────────────────────────────────────────────────────

  Widget _buildTripCard() {
    final trip = TripService.instance;
    final elapsed = trip.elapsed;
    final h = elapsed.inHours;
    final m = elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    final timeStr = h > 0 ? '$h:$m:$s' : '$m:$s';
    final score = trip.driveScore;
    final scoreTone = _driveScoreTone(score);
    final efficiency = trip.fuelEfficiencyL100km;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(
          context.tr('dash_trip_computer'),
          trailing: TextButton(
            onPressed: () => setState(() => trip.reset()),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.accentCyan,
              minimumSize: Size(44.r, 44.r),
              padding: EdgeInsets.symmetric(horizontal: 10.w),
            ),
            child: Text(
              context.tr('dash_reset'),
              style: AppTextStyles.label.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.accentCyan,
              ),
            ),
          ),
        ),
        SizedBox(height: 4.h),
        _tileRow([
          KitMetric(
            label: context.tr('dash_distance'),
            value: trip.distanceKm.toStringAsFixed(1),
            unit: context.tr('unit_km'),
          ),
          KitMetric(label: context.tr('dash_time'), value: timeStr),
        ]),
        SizedBox(height: 8.h),
        _tileRow([
          KitMetric(
            label: context.tr('dash_avg_speed'),
            value: trip.avgSpeedKmh.toStringAsFixed(0),
            unit: context.tr('unit_kmh'),
          ),
          KitMetric(
            label: context.tr('dash_efficiency'),
            value: efficiency > 0 ? efficiency.toStringAsFixed(1) : '--',
            unit: efficiency > 0 ? 'L/100km' : null,
          ),
        ]),
        SizedBox(height: 8.h),
        _tileRow([
          KitMetric(
            label: context.tr('dash_fuel_used'),
            value: trip.fuelUsedL.toStringAsFixed(2),
            unit: 'L',
          ),
          // ── Drive score ──
          KitCard(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  KitCaption(context.tr('drive_score')),
                  SizedBox(height: 6.h),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text.rich(
                        TextSpan(
                          text: '$score',
                          style: AppTextStyles.headline.copyWith(
                            fontSize: 26.sp,
                            color: scoreTone.color,
                          ),
                          children: [
                            TextSpan(
                              text: ' /100',
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 12.sp,
                              ),
                            ),
                          ],
                        ),
                        textDirection: TextDirection.ltr,
                        maxLines: 1,
                      ),
                  ),
                  SizedBox(height: 6.h),
                  KitChip(_driveScoreLabel(score), tone: scoreTone),
                ],
              ),
            ),
          ),
        ]),
      ],
    );
  }

  // Same bands as TripService.driveScoreLabel, localized.
  String _driveScoreLabel(int score) {
    if (score >= 85) return context.tr('dash_drive_eco');
    if (score >= 65) return context.tr('dash_drive_normal');
    if (score >= 45) return context.tr('dash_drive_sporty');
    return context.tr('dash_drive_aggressive');
  }

  KitTone _driveScoreTone(int score) {
    if (score >= 85) return KitTone.ok;
    if (score >= 65) return KitTone.cyan;
    if (score >= 45) return KitTone.warn;
    return KitTone.crit;
  }

  /// Two gauge cards side by side (same content height, no intrinsics).
  Widget _gaugeRow(List<Widget> cards) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: cards[0]),
      SizedBox(width: 8.w),
      Expanded(child: cards[1]),
    ],
  );

  /// Equal-height row of cards that always fills the width: null entries
  /// (optional sensors the car doesn't report) are dropped and the remaining
  /// cards share the row, so a partial row never leaves an empty slot.
  Widget _tileRow(List<Widget?> tiles) {
    final present = tiles.whereType<Widget>().toList();
    final children = <Widget>[];
    for (var i = 0; i < present.length; i++) {
      if (i > 0) children.add(SizedBox(width: 8.w));
      children.add(Expanded(child: present[i]));
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  // ── Health card ───────────────────────────────────────────────────────────

  Widget _buildHealthCard() {
    final connected = OBDService.instance.isInitialized;
    return KitCard(
      padding: EdgeInsets.all(16.r),
      child: connected ? _buildHealthConnected() : _buildHealthDisconnected(),
    );
  }

  /// No fault list was read, from the engine or any module: a score would
  /// call a car nobody has checked "excellent".
  bool get _healthUnknown =>
      OBDService.instance.dtcsUnread &&
      !_modules.values.any((m) => m.wasRead);

  Widget _buildHealthConnected() {
    if (_healthUnknown) {
      return Column(
        key: const ValueKey('dash_health_unknown'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KitCaption(context.tr('dash_overall_health')),
          SizedBox(height: 4.h),
          Text(
            context.tr('dash_health_unknown'),
            style: AppTextStyles.label.copyWith(color: KitTone.warn.color),
          ),
        ],
      );
    }
    final score = _healthScore;
    final label = _healthLabel;
    final tone = _healthTone;
    final confirmed = _confirmedDtcs + _moduleDtcCount(pending: false);
    final pending = _pendingDtcs + _moduleDtcCount(pending: true);
    final hasCodes = confirmed > 0 || pending > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KitCaption(context.tr('dash_overall_health')),
                  SizedBox(height: 4.h),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.headline.copyWith(
                      fontSize: 24.sp,
                      color: tone.color,
                    ),
                  ),
                  if (!hasCodes && !_scanningDtcs) ...[
                    SizedBox(height: 2.h),
                    Text(
                      context.tr('dash_no_issues'),
                      style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(width: 12.w),
            Semantics(
              label: '${context.tr('dash_overall_health')}: $score / 100',
              child: KitHealthRing(
                score: score,
                color: tone.solid,
                size: 96,
                stroke: 10,
              ),
            ),
          ],
        ),

        // ── DTC alert ───────────────────────────────────────────────────
        if (hasCodes) ...[
          SizedBox(height: 12.h),
          _buildFaultLine(confirmed, pending),
        ],
      ],
    );
  }

  /// Every fault the health card counts, in one list: the engine's and
  /// each module's. Each one opens its illustrated explanation.
  void _openAllFaults() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/all-faults'),
        builder: (_) => AllFaultsScreen(
          engineCodes: _engineCodes,
          moduleCodes: {
            for (final e in _modules.entries)
              if (e.value.dtcs.isNotEmpty) e.key: e.value.dtcs,
          },
          vin: _vin,
          repository: _dtcRepo,
        ),
      ),
    );
  }

  Widget _buildFaultLine(int confirmed, int pending) {
    final tone = confirmed > 0 ? KitTone.orange : KitTone.warn;
    return Semantics(
      button: true,
      hint: context.tr('faults_all_open_hint'),
      child: Material(
        color: tone.soft,
        borderRadius: BorderRadius.circular(12.r),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('dash_fault_line'),
          onTap: _openAllFaults,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
            child: _faultLineContent(confirmed, pending, tone),
          ),
        ),
      ),
    );
  }

  Widget _faultLineContent(int confirmed, int pending, KitTone tone) {
    return Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: tone.color, size: 16.r),
          SizedBox(width: 8.w),
          Expanded(
            child: Text(
              context
                  .tr(confirmed == 0
                      ? (pending == 1
                          ? 'dash_pending_only_one'
                          : 'dash_pending_only_many')
                      : confirmed == 1
                          ? 'dash_fault_code_n'
                          : 'dash_fault_codes_n')
                  .replaceAll('{n}', '${confirmed == 0 ? pending : confirmed}'),
              style: AppTextStyles.label.copyWith(
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
                color: tone.color,
              ),
            ),
          ),
          // Pending (mode 07) codes: not confirmed faults yet.
          if (confirmed > 0 && pending > 0) ...[
            SizedBox(width: 6.w),
            KitChip(
              context.tr('dash_pending_codes_n').replaceAll('{n}', '$pending'),
              tone: KitTone.warn,
            ),
          ],
          SizedBox(width: 6.w),
          Icon(Icons.chevron_right_rounded, color: tone.color, size: 18.r),
        ],
    );
  }

  Widget _buildHealthDisconnected() {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KitCaption(context.tr('dash_overall_health')),
              SizedBox(height: 4.h),
              Text(
                '--',
                style: AppTextStyles.headline.copyWith(
                  fontSize: 24.sp,
                  color: AppColors.textMuted,
                ),
              ),
              SizedBox(height: 2.h),
              Text(
                context.tr('dash_connect_for_health'),
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12.sp,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: 12.w),
        // Empty ring: no score until a scan has run.
        Container(
          width: 96.r,
          height: 96.r,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: KitColors.track, width: 10.r),
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.bluetooth_searching_rounded,
            color: AppColors.textSecondary,
            size: 28.r,
          ),
        ),
      ],
    );
  }

  // ── Live data ─────────────────────────────────────────────────────────────

  Widget _buildLiveDataSection() {
    return StreamBuilder<OBDLiveData>(
      stream: OBDService.instance.liveDataStream,
      initialData: OBDService.instance.currentData,
      builder: (context, _) {
        // The service's snapshot, not the builder's: StreamBuilder keeps its
        // last event across a disconnect / drop (and a reconnect), while
        // OBDService resets currentData on each — so the tiles go back to
        // '--' instead of freezing the last readings as if live. It is the
        // event just delivered while polling.
        final d = OBDService.instance.currentData;
        final connected = OBDService.instance.isInitialized;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.tr('live_data'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.title,
                  ),
                ),
                if (connected) ...[
                  Semantics(
                    button: true,
                    child: Material(
                      color: Colors.transparent,
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () =>
                            Navigator.pushNamed(context, AppRoutes.liveGraph),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: 40.r),
                          child: Center(
                            widthFactor: 1,
                            child: KitChip(
                              context.tr('graph'),
                              tone: KitTone.cyan,
                              icon: Icons.show_chart_rounded,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 10.w),
                  // Live indicator.
                  Container(
                    width: 8.r,
                    height: 8.r,
                    decoration: BoxDecoration(
                      color: AppColors.statusOk,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(color: AppColors.statusOk, blurRadius: 6.r),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            SizedBox(height: 8.h),
            // ── Arc gauges: RPM + Speed ──────────────────────────────────
            _gaugeRow([
              KitCard(
                padding: EdgeInsets.fromLTRB(12.w, 12.h, 12.w, 10.h),
                child: OBDGauge(
                  value: d.rpm,
                  unsupported: d.isUnsupported(OBDReading.rpm),
                  unsupportedLabel: context.tr('dash_lamp_na'),
                  max: 8000,
                  label: 'RPM',
                  unit: 'rpm',
                  color: AppColors.accentCyan,
                  dangerAt: 6500,
                ),
              ),
              KitCard(
                padding: EdgeInsets.fromLTRB(12.w, 12.h, 12.w, 10.h),
                child: OBDGauge(
                  value: d.speedKmh,
                  unsupported: d.isUnsupported(OBDReading.speed),
                  unsupportedLabel: context.tr('dash_lamp_na'),
                  max: 240,
                  label: context.tr('dash_speed'),
                  unit: context.tr('unit_kmh'),
                  color: AppColors.accentOrange,
                ),
              ),
            ]),
            SizedBox(height: 8.h),
            _tileRow([
              _LiveTile(
                label: context.tr('dash_coolant'),
                value: d.coolantTempC != null
                    ? d.coolantTempC!.toStringAsFixed(0)
                    : '--',
                unsupported: d.isUnsupported(OBDReading.coolantTemp),
                unit: '°C',
                status: d.coolantTempC != null && d.coolantTempC! >= 105
                    ? KitTone.crit
                    : null,
              ),
              _LiveTile(
                label: context.tr('dash_air_temp'),
                value: d.intakeAirTempC != null
                    ? d.intakeAirTempC!.toStringAsFixed(0)
                    : '--',
                unsupported: d.isUnsupported(OBDReading.intakeAirTemp),
                unit: '°C',
                status: d.intakeAirTempC != null && d.intakeAirTempC! > 60
                    ? KitTone.crit
                    : null,
              ),
              _LiveTile(
                label: context.tr('battery'),
                value: d.batteryVoltage != null
                    ? d.batteryVoltage!.toStringAsFixed(1)
                    : '--',
                unsupported: d.isUnsupported(OBDReading.batteryVoltage),
                unit: 'V',
                status: d.batteryVoltage != null && d.batteryVoltage! < 11.5
                    ? KitTone.crit
                    : null,
              ),
            ]),
            SizedBox(height: 8.h),
            _tileRow([
              // Diesels (and some petrol cars) report the pedal, not a
              // throttle plate.
              if (_isDiesel ||
                  (d.throttlePct == null && d.acceleratorPedalPct != null))
                _LiveTile(
                  label: context.tr('accel_pedal'),
                  value: d.acceleratorPedalPct != null
                      ? d.acceleratorPedalPct!.toStringAsFixed(1)
                      : '--',
                  unsupported: d.isUnsupported(OBDReading.acceleratorPedal),
                  unit: '%',
                )
              else
                _LiveTile(
                  label: context.tr('throttle'),
                  value: d.throttlePct != null
                      ? d.throttlePct!.toStringAsFixed(1)
                      : '--',
                  unsupported: d.isUnsupported(OBDReading.throttle),
                  unit: '%',
                ),
              _LiveTile(
                label: context.tr('fuel'),
                value: d.fuelLevelPct != null
                    ? d.fuelLevelPct!.toStringAsFixed(1)
                    : '--',
                unsupported: d.isUnsupported(OBDReading.fuelLevel),
                unit: '%',
              ),
              _LiveTile(
                label: context.tr('dash_engine_load'),
                value: d.engineLoad != null
                    ? d.engineLoad!.toStringAsFixed(1)
                    : '--',
                unsupported: d.isUnsupported(OBDReading.engineLoad),
                unit: '%',
              ),
            ]),
            SizedBox(height: 8.h),
            // ── MAP + Timing advance (diesel: rail pressure + oil temp) ──
            _tileRow([
              _LiveTile(
                label: context.tr('dash_map'),
                value: d.mapKpa != null
                    ? d.mapKpa!.toStringAsFixed(0)
                    : '--',
                unsupported: d.isUnsupported(OBDReading.map),
                unit: 'kPa',
              ),
              if (_isDiesel) ...[
                _buildRailPressureTile(d),
                _buildOilTempTile(d),
              ] else ...[
                _buildTimingTile(d),
                // GDI petrol engines may report rail pressure too.
                if (d.fuelRailPressureKpa != null)
                  _buildRailPressureTile(d),
              ],
            ]),
            // ── Fuel trim Bank 1 + oil temp (petrol only) ────────────────
            if (!_isDiesel) ...[
              SizedBox(height: 8.h),
              _tileRow([
                _buildFuelTrimTile('STFT B1', d, OBDReading.fuelTrimShortB1),
                _buildFuelTrimTile('LTFT B1', d, OBDReading.fuelTrimLongB1),
                _buildOilTempTile(d),
              ]),
            ],
            // ── Fuel trim Bank 2 (V6/V8) ─────────────────────────────────
            if (d.fuelTrimShortB2 != null || d.fuelTrimLongB2 != null) ...[
              SizedBox(height: 8.h),
              _tileRow([
                _buildFuelTrimTile('STFT B2', d, OBDReading.fuelTrimShortB2),
                _buildFuelTrimTile('LTFT B2', d, OBDReading.fuelTrimLongB2),
              ]),
            ],
            // ── O2 sensor voltages (diesel: only if it reports any) ──────
            if (!_isDiesel ||
                d.o2B1S1Voltage != null ||
                d.lambdaB1S1 != null ||
                d.o2B1S2Voltage != null) ...[
              SizedBox(height: 8.h),
              _tileRow([
                // Wide-band upstream sensors report λ instead of volts.
                if (d.o2B1S1Voltage == null && d.lambdaB1S1 != null)
                  _buildLambdaTile('O2 B1S1', d.lambdaB1S1!)
                else
                  _buildO2Tile('O2 B1S1', d, OBDReading.o2B1S1),
                _buildO2Tile('O2 B1S2', d, OBDReading.o2B1S2),
                _buildO2Tile('O2 B2S1', d, OBDReading.o2B2S1),
              ]),
            ],
          ],
        );
      },
    );
  }

  // Fuel trim tile: green = normal (±10 %), yellow = moderate (±20 %),
  // red = severe lean / rich.
  Widget _buildFuelTrimTile(String label, OBDLiveData d, OBDReading reading) {
    final value = d.valueOf(reading);
    final hasValue = value != null;
    final status = !hasValue
        ? null
        : value.abs() <= 10
        ? KitTone.ok
        : value.abs() <= 20
        ? KitTone.warn
        : KitTone.crit;
    final prefix = hasValue && value > 0 ? '+' : '';
    return _LiveTile(
      label: label,
      value: hasValue ? '$prefix${value.toStringAsFixed(1)}' : '--',
      unsupported: d.isUnsupported(reading),
      unit: '%',
      status: status,
    );
  }

  Widget _buildO2Tile(String label, OBDLiveData d, OBDReading reading) {
    final voltage = d.valueOf(reading);
    // O2 sensor voltage 0–1.275 V.
    // < 0.1 V  = lean   (or sensor cold/dead)
    // 0.1–0.9  = cycling — healthy, engine controlling fuel properly
    // > 0.9 V  = rich
    // ~0.45 V  = stuck — sensor dead or lazy
    final KitTone? status;
    if (voltage == null) {
      status = null;
    } else if (voltage < 0.1) {
      status = KitTone.warn; // lean
    } else if (voltage > 0.9) {
      status = KitTone.orange; // rich
    } else if ((voltage - 0.45).abs() < 0.05) {
      status = KitTone.crit; // stuck ~0.45V → dead sensor
    } else {
      status = KitTone.ok; // cycling normally
    }
    return _LiveTile(
      label: label,
      value: voltage != null ? voltage.toStringAsFixed(2) : '--',
      unsupported: d.isUnsupported(reading),
      unit: 'V',
      status: status,
    );
  }

  Widget _buildTimingTile(OBDLiveData d) {
    final deg = d.timingAdvanceDeg;
    // Shown as a plain number, never coloured. Retarded (negative) timing is
    // normal on a healthy engine — cold-start catalyst heating, gear-shift
    // torque cut, overrun — and generic OBD cannot tell it from knock, so a
    // red or amber tile would accuse the engine or the fuel without proof.
    final prefix = deg != null && deg > 0 ? '+' : '';
    return _LiveTile(
      label: context.tr('timing'),
      value: deg != null ? '$prefix${deg.toStringAsFixed(1)}°' : '--',
      unsupported: d.isUnsupported(OBDReading.timingAdvance),
    );
  }

  Widget _buildOilTempTile(OBDLiveData d) {
    final oilTempC = d.oilTempC;
    return _LiveTile(
      label: context.tr('dash_oil_temp'),
      value: oilTempC != null ? oilTempC.toStringAsFixed(0) : '--',
      unsupported: d.isUnsupported(OBDReading.oilTemp),
      unit: '°C',
      status: oilTempC != null && oilTempC > 130 ? KitTone.crit : null,
    );
  }

  // Fuel rail gauge pressure, shown in MPa (common-rail diesel: ~25–35 MPa
  // at idle, up to ~200 MPa under load; GDI petrol: ~4–20 MPa).
  Widget _buildRailPressureTile(OBDLiveData d) {
    final kpa = d.fuelRailPressureKpa;
    return _LiveTile(
      label: context.tr('rail_pressure'),
      value: kpa != null ? (kpa / 1000).toStringAsFixed(1) : '--',
      unsupported: d.isUnsupported(OBDReading.fuelRailPressure),
      unit: 'MPa',
    );
  }

  Widget _buildLambdaTile(String label, double lambda) {
    // Wide-band sensor equivalence ratio: 1.00 = stoichiometric.
    // Petrol closed loop holds ~0.97–1.03; outside that it runs rich (< 1)
    // or lean (> 1). Diesels run lean (λ well above 1) by design.
    final KitTone status;
    if (_isDiesel || (lambda - 1).abs() <= 0.03) {
      status = KitTone.ok;
    } else if (lambda < 1) {
      status = KitTone.orange; // rich
    } else {
      status = KitTone.warn; // lean
    }
    return _LiveTile(
      label: label,
      value: 'λ ${lambda.toStringAsFixed(2)}',
      status: status,
    );
  }

  // ── Warning lights ────────────────────────────────────────────────────────

  Widget _buildWarningLightsSection() {
    final connected = OBDService.instance.isInitialized;
    return KitCard(
      padding: EdgeInsets.fromLTRB(10.w, 6.h, 10.w, 12.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.only(start: 4.w),
            child: _sectionTitle(
              context.tr('warning_lights'),
              size: 16,
              trailing: _scanningDtcs
                  ? Padding(
                      padding: EdgeInsets.all(13.r),
                      child: SizedBox.square(
                        dimension: 18.r,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.accentCyan,
                        ),
                      ),
                    )
                  : connected
                  ? IconButton(
                      onPressed: () {
                        _fetchDtcsAndUpdateLights();
                        _scanModules();
                      },
                      tooltip: context.tr('dash_refresh_lamps'),
                      icon: Icon(
                        Icons.refresh_rounded,
                        color: AppColors.accentCyan,
                        size: 22.r,
                      ),
                    )
                  // Same height as the button, so the grid doesn't jump.
                  : SizedBox(height: 44.r),
            ),
          ),
          SizedBox(height: 4.h),
          GridView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              crossAxisSpacing: 6.w,
              mainAxisSpacing: 6.w,
              // Dot + up to two label lines.
              mainAxisExtent: 26.h + 13.r + 2 * 11.sp * 1.3 + 2,
            ),
            itemCount: warningLights.length,
            itemBuilder: (context, index) {
              final light = warningLights[index];
              return _buildWarningLight(
                light['label'] as String,
                light['active'] as bool,
                light['codes'] as List<String>,
              );
            },
          ),
          SizedBox(height: 12.h),
          _buildLampLegend(),
          if (connected) ...[
            SizedBox(height: 10.h),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.w),
              child: Row(
                key: const ValueKey('dash_lamps_limited_note'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: AppColors.accentCyan,
                    size: 16.r,
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: Text(
                      context.tr('dash_lamps_limited_body'),
                      style: AppTextStyles.caption.copyWith(height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// What the dot colors mean — grey is "not readable", never "OK".
  Widget _buildLampLegend() {
    Widget item(Color dot, String key) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8.r,
          height: 8.r,
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
        SizedBox(width: 5.w),
        Text(context.tr(key), style: AppTextStyles.caption),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Wrap(
        spacing: 14.w,
        runSpacing: 6.h,
        children: [
          item(AppColors.statusOk, 'dash_lamp_ok'),
          item(AppColors.statusWarning, 'dash_lamp_warn'),
          item(AppColors.statusCritical, 'dash_lamp_crit'),
          item(AppColors.textMuted, 'dash_lamp_na'),
        ],
      ),
    );
  }

  /// Lamps whose reported fault is serious enough to show red: a misfire
  /// (can destroy the catalytic converter) or an airbag fault (code), and
  /// engine overheating or oil over-temperature (live sensor).
  bool _isSevereLamp(String label, bool dtcActive, bool sensorActive) =>
      switch (label) {
        'misfire' || 'airbag' => dtcActive,
        'temp' || 'oil' => sensorActive,
        _ => false,
      };

  Widget _buildWarningLight(
    String label,
    bool scanActive,
    List<String> scanCodes,
  ) {
    final connected = OBDService.instance.isInitialized;
    // The lamp's own module, when it was read: its codes count like the
    // standard scan's, and an empty list is a real "OK".
    final module = connected ? _modules[_lampModules[label]] : null;
    final extra = connected ? _modules[_lampExtraModules[label]] : null;
    final moduleRead = (module?.wasRead ?? false) || (extra?.wasRead ?? false);
    final moduleCodes = [
      ..._moduleCodes(_lampModules[label]),
      ..._moduleCodes(_lampExtraModules[label]),
    ];
    final codes = <String>{...scanCodes, ...moduleCodes}.toList();
    final dtcActive = scanActive || moduleCodes.isNotEmpty;
    // Light activates from a DTC match OR from a live sensor threshold.
    // The service light follows the maintenance tracker directly, so it
    // stays current after the user logs a service (connected or not).
    final sensorActive = _sensorWarnings[label] ?? false;
    final serviceDue = MaintenanceService.instance.dueCount > 0;
    final active = label == 'service'
        ? serviceDue
        : connected && (dtcActive || sensorActive);
    // Not reachable by a standard scan and nothing reported: "N/A", not OK.
    final unreadable = !active &&
        connected &&
        !moduleRead &&
        _notStandardObdLamps.contains(label);

    final LampState state;
    if (active) {
      state = _isSevereLamp(label, dtcActive, sensorActive)
          ? LampState.crit
          : LampState.warn;
    } else if (label == 'service' || (connected && !unreadable)) {
      state = LampState.ok;
    } else {
      // Unreadable by OBD-II, or no adapter to read it with.
      state = LampState.unavailable;
    }

    return KitLampTile(
      key: unreadable ? ValueKey('dash_lamp_na_$label') : null,
      label: context.tr(label),
      state: state,
      semanticsValue: context.tr(switch (state) {
        LampState.ok => 'dash_lamp_ok',
        LampState.warn => 'dash_lamp_warn',
        LampState.crit => 'dash_lamp_crit',
        LampState.unavailable => 'dash_lamp_na',
      }),
      onTap: active && codes.isNotEmpty
          ? () => _showDtcBottomSheet(context, label, codes, state)
          : _deepCheckable(label)
          ? () => _openDeepCheck(label)
          : unreadable
          ? () => ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  // The module's own answer, when there was one to record:
                  // it is the difference between "we asked the wrong
                  // address" and "the module is there and refused".
                  content: Text(
                    [
                      context.tr('dash_lamps_limited_body'),
                      ?module?.detail,
                    ].join('\n\n'),
                  ),
                  duration: const Duration(seconds: 12),
                ),
              )
          : null,
    );
  }

  void _showDtcBottomSheet(
    BuildContext ctx,
    String label,
    List<String> codes,
    LampState state,
  ) {
    final repo = _dtcRepo;
    final langCode = Localizations.localeOf(ctx).languageCode;
    final isArabic = langCode == 'ar';
    final tone = state == LampState.crit ? KitTone.crit : KitTone.warn;
    // Only a lamp whose own module we read can be cleared: mode 04 reaches
    // the engine only, and clearing that instead would leave this light on.
    final clearable = _clearableModule(label);

    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        builder: (_, scrollCtrl) => Container(
          decoration: BoxDecoration(
            color: KitColors.screen,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
            border: Border.all(color: KitColors.line),
          ),
          child: Column(
            children: [
              // Handle bar
              Padding(
                padding: EdgeInsets.symmetric(vertical: 12.h),
                child: Container(
                  width: 40.w,
                  height: 4.h,
                  decoration: BoxDecoration(
                    color: KitColors.raised,
                    borderRadius: BorderRadius.circular(2.r),
                  ),
                ),
              ),
              // Header
              Padding(
                padding: EdgeInsets.fromLTRB(20.w, 0, 20.w, 16.h),
                child: Row(
                  children: [
                    KitIconBadge(_lampIcon(label), tone: tone, size: 44),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ctx.tr(label),
                            style: AppTextStyles.title.copyWith(
                              color: tone.color,
                            ),
                          ),
                          Text(
                            '${codes.length} ${ctx.tr(codes.length == 1 ? 'code_detected' : 'codes_detected')}',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12.sp,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(color: KitColors.line, height: 1),
              // Code list
              Expanded(
                child: ListView.builder(
                  controller: scrollCtrl,
                  padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
                  itemCount: codes.length,
                  itemBuilder: (_, i) => _DtcDetailCard(
                    code: codes[i],
                    repo: repo,
                    langCode: langCode,
                    isArabic: isArabic,
                    // Engine codes on a lamp came from the standard scan,
                    // not from the lamp's module.
                    module: codes[i].startsWith('P')
                        ? null
                        : _lampModules[label],
                    maker: OBDService.instance.profileFor(_vin)?.id,
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 8.h),
                child: KitButton(
                  label: ctx.tr('ask_ai_codes'),
                  icon: Icons.auto_awesome_rounded,
                  onPressed: () => openModuleChat(
                    ctx,
                    _vin,
                    lampAiCodes(_lampModules[label], codes),
                  ),
                ),
              ),
              if (_deepCheckable(label))
                Padding(
                  padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 8.h),
                  child: KitButton(
                    label: ctx.tr('deep_check'),
                    icon: Icons.manage_search_rounded,
                    variant: KitButtonVariant.ghost,
                    onPressed: () => _openDeepCheck(label),
                  ),
                ),
              if (clearable != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
                  child: KitButton(
                    label: ctx.tr('clear_module'),
                    icon: Icons.delete_sweep_outlined,
                    variant: KitButtonVariant.ghost,
                    onPressed: () => _clearModule(ctx, label),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// A lamp whose own module this car's maker has an address for, on a
  /// live link: it can open the module's deep check.
  bool _deepCheckable(String label) {
    final module = _lampModules[label];
    if (module == null || !OBDService.instance.isInitialized) return false;
    return OBDService.instance.profileFor(_vin)?.modules.containsKey(module) ??
        false;
  }

  void _openDeepCheck(String label) {
    final module = _lampModules[label];
    if (module == null) return;
    final extra = _lampExtraModules[label];
    final hasExtra =
        extra != null &&
        (OBDService.instance.profileFor(_vin)?.modules.containsKey(extra) ??
            false);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ModuleDetailScreen(
          module: module,
          title: context.tr(label),
          vin: _vin,
          extraModules: [if (hasExtra) extra],
        ),
      ),
    );
  }

  /// The module a lamp's codes came from, when they came from one we
  /// read. Null for the standard-OBD lamps, whose codes the engine holds.
  VehicleModule? _clearableModule(String label) {
    final module = _lampModules[label];
    if (module == null) return null;
    return (_modules[module]?.wasRead ?? false) ? module : null;
  }

  /// Clears one module's stored codes, after saying plainly what that
  /// does and does not do, then re-reads the module so the screen shows
  /// whether the fault came straight back.
  Future<void> _clearModule(BuildContext sheetCtx, String label) async {
    final module = _clearableModule(label);
    if (module == null) return;
    final confirmed = await showDialog<bool>(
      context: sheetCtx,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: KitColors.card,
        title: Text(
          dialogCtx.tr('clear_module_title'),
          style: AppTextStyles.title,
        ),
        content: Text(
          dialogCtx.tr('clear_module_body'),
          style: AppTextStyles.caption,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(dialogCtx.tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(dialogCtx.tr('clear_module')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    var result = await OBDService.instance.clearModuleDtcs(_vin, module);
    // The lamp's second module (BMW's crash sensor) is cleared with it
    // when it was read and holds codes; its failure is reported too.
    final extra = _lampExtraModules[label];
    if (result.ok &&
        extra != null &&
        (_modules[extra]?.wasRead ?? false) &&
        (_modules[extra]?.dtcs.isNotEmpty ?? false)) {
      result = await OBDService.instance.clearModuleDtcs(_vin, extra);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            result.ok
                ? context.tr('clear_module_done')
                : [
                    context.tr('clear_module_failed'),
                    ?result.detail,
                  ].join('\n\n'),
          ),
          duration: const Duration(seconds: 8),
        ),
      );
    // The module is the truth: read it again rather than assume the
    // codes are gone.
    if (result.ok) await _scanModules();
  }

  /// Line icon for a warning-light family (DTC sheet header).
  static IconData _lampIcon(String label) => switch (label) {
    'battery' => Icons.battery_alert_rounded,
    'oil' => Icons.oil_barrel_outlined,
    'abs' => Icons.album_outlined,
    'airbag' => Icons.airline_seat_recline_normal_rounded,
    'temp' => Icons.thermostat_rounded,
    'fuel' || 'fuel_pressure' => Icons.local_gas_station_outlined,
    'exhaust' || 'egr' => Icons.air_rounded,
    'transmission' => Icons.settings_input_component_outlined,
    'misfire' => Icons.local_fire_department_outlined,
    'o2_sensor' || 'maf_sensor' => Icons.sensors_rounded,
    'fuel_trim' => Icons.tune_rounded,
    'injector' => Icons.water_drop_outlined,
    'network' => Icons.lan_outlined,
    'traction' => Icons.track_changes_rounded,
    'steering' => Icons.trip_origin_rounded,
    'throttle' => Icons.speed_rounded,
    'body' => Icons.lightbulb_outline_rounded,
    _ => Icons.warning_amber_rounded,
  };

  // ── Quick scan ────────────────────────────────────────────────────────────

  Widget _buildQuickScanButton() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KitButton(
          label: context.tr('quick_scan'),
          icon: Icons.manage_search_rounded,
          onPressed: () =>
              Navigator.pushNamed(context, AppRoutes.diagnosticCodes),
        ),
        SizedBox(height: 6.h),
        Text(
          context.tr('run_diagnostics'),
          textAlign: TextAlign.center,
          style: AppTextStyles.caption,
        ),
      ],
    );
  }

  /// Entry card (maintenance tracker, video tutorials): tinted icon badge,
  /// title + subtitle, chevron.
  Widget _entryCard({
    required IconData icon,
    required KitTone tone,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return KitCard(
      onTap: onTap,
      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
      child: Row(
        children: [
          KitIconBadge(icon, tone: tone, size: 44),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  subtitle,
                  style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                ),
              ],
            ),
          ),
          SizedBox(width: 8.w),
          Icon(
            Icons.chevron_right_rounded,
            color: AppColors.textSecondary,
            size: 22.r,
          ),
        ],
      ),
    );
  }

  // Permanent entry to the maintenance tracker — the due banner only shows
  // once a logged service falls due, which needs the tracker first.
  Widget _buildMaintenanceCard() => _entryCard(
    icon: Icons.car_repair_rounded,
    tone: KitTone.warn,
    title: context.tr('maintenance_tracker'),
    subtitle: context.tr('dash_maintenance_sub'),
    onTap: () => Navigator.pushNamed(context, AppRoutes.maintenance),
  );

  Widget _buildPrePurchaseCard() => _entryCard(
    icon: Icons.fact_check_outlined,
    tone: KitTone.orange,
    title: context.tr('pp_open'),
    subtitle: context.tr('pp_open_sub'),
    onTap: () => Navigator.pushNamed(context, AppRoutes.prePurchase),
  );

  Widget _buildEngineHealthCard() => _entryCard(
    icon: Icons.monitor_heart_outlined,
    tone: KitTone.ok,
    title: context.tr('eh_open'),
    subtitle: context.tr('eh_open_sub'),
    onTap: () => Navigator.pushNamed(context, AppRoutes.engineHealth),
  );

  Widget _buildVideoTutorialsCard() => _entryCard(
    icon: Icons.video_library_rounded,
    tone: KitTone.cyan,
    title: context.tr('video_tutorials'),
    subtitle: context.tr('learn_to_fix'),
    onTap: () => Navigator.pushNamed(context, AppRoutes.videoTutorials),
  );

  Widget _buildRecentScansSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(
          context.tr('recent_scans'),
          trailing: TextButton(
            onPressed: () => Navigator.pushNamed(context, '/history'),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.accentCyan,
              minimumSize: Size(44.r, 44.r),
              padding: EdgeInsets.symmetric(horizontal: 10.w),
            ),
            child: Text(
              context.tr('history'),
              style: AppTextStyles.label.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.accentCyan,
              ),
            ),
          ),
        ),
        SizedBox(height: 4.h),
        KitCard(
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 20.h),
          child: Column(
            children: [
              const KitIconBadge(
                Icons.history_toggle_off_rounded,
                tone: KitTone.neutral,
              ),
              SizedBox(height: 10.h),
              Text(
                context.tr('no_scans_yet'),
                textAlign: TextAlign.center,
                style: AppTextStyles.label.copyWith(
                  fontWeight: FontWeight.w400,
                  color: AppColors.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Bottom navigation ─────────────────────────────────────────────────────

  Widget _buildBottomNavBar() {
    return Container(
      decoration: const BoxDecoration(
        color: KitColors.navBar,
        border: Border(top: BorderSide(color: KitColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(4.w, 6.h, 4.w, 6.h),
          child: Row(
            children: [
              Expanded(child: _buildNavItem(Icons.home, context.tr('home'), 0)),
              Expanded(child: _buildNavItem(Icons.search, context.tr('scan'), 1)),
              Expanded(child: _buildNavItem(Icons.vpn_key, context.tr('smart_key'), 2)),
              Expanded(child: _buildNavItem(Icons.history, context.tr('history'), 3)),
              Expanded(child: _buildNavItem(Icons.settings, context.tr('settings'), 4)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(IconData icon, String label, int index) {
    final isSelected = _selectedIndex == index;
    final color = isSelected ? AppColors.accentCyan : AppColors.textSecondary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14.r),
        onTap: () {
          // Home is this screen; the other tabs are pushed on top of it.
          final route = switch (index) {
            1 => AppRoutes.diagnosticCodes,
            2 => AppRoutes.smartKey,
            3 => AppRoutes.history,
            4 => AppRoutes.settings,
            _ => null,
          };
          setState(() => _selectedIndex = index);
          if (route == null) return;
          // Highlight the tab while its screen is up, then give the highlight
          // back to Home when the user returns to the dashboard.
          Navigator.pushNamed(context, route).then((_) {
            if (mounted) setState(() => _selectedIndex = 0);
          });
        },
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 4.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 4.h),
                decoration: BoxDecoration(
                  color: isSelected ? KitTone.cyan.soft : Colors.transparent,
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Icon(icon, color: color, size: 22.r),
              ),
              SizedBox(height: 4.h),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                  color: color,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Live-data tile ───────────────────────────────────────────────────────────

/// One live parameter: grey caption, big left-to-right reading with a small
/// unit, and an optional status dot (green / yellow / orange / red). The
/// reading turns yellow / orange / red when out of range; '--' (no data) is
/// muted, and so is the "N/A" shown instead when the car is known not to
/// provide the reading ([unsupported]). The value and the unit are separate [Text]s laid out left to right
/// (units here are symbols: °C, V, %, kPa, MPa) with the same thin gap in
/// every tile — callers pass the bare number as [value] and the symbol as
/// [unit], never a pre-joined "13.9V".
class _LiveTile extends StatelessWidget {
  const _LiveTile({
    required this.label,
    required this.value,
    this.unit = '',
    this.status,
    this.unsupported = false,
  });

  final String label;

  /// Without a value: this car doesn't have the reading ("N/A"), as opposed
  /// to '--' while it hasn't arrived yet.
  final bool unsupported;
  final String value;
  final String unit;
  final KitTone? status;

  @override
  Widget build(BuildContext context) {
    final noData = value == '--';
    final text = noData && unsupported ? context.tr('dash_lamp_na') : value;
    final s = status;
    final valueColor = noData
        ? AppColors.textMuted
        : (s == null || s == KitTone.ok)
        ? AppColors.textLight
        : s.color;
    return KitCard(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 12.h),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(height: 1.3),
                  ),
                ),
                if (s != null && !noData) ...[
                  SizedBox(width: 4.w),
                  Padding(
                    padding: EdgeInsets.only(top: 4.h),
                    child: Container(
                      width: 7.r,
                      height: 7.r,
                      decoration: BoxDecoration(
                        color: s.solid,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: s.solid, blurRadius: 5.r)],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const Spacer(),
            SizedBox(height: 6.h),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                textDirection: TextDirection.ltr,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    text,
                    key: noData && unsupported
                        ? const ValueKey('live_tile_na')
                        : null,
                    maxLines: 1,
                    textDirection: noData && unsupported
                        ? null
                        : TextDirection.ltr,
                    style: AppTextStyles.headline.copyWith(
                      fontSize: 19.sp,
                      color: valueColor,
                    ),
                  ),
                  if (unit.isNotEmpty && !noData) ...[
                    // Thin space (~1/6 em of the 19 sp reading).
                    SizedBox(width: 3.w),
                    Text(
                      unit,
                      textDirection: TextDirection.ltr,
                      style: AppTextStyles.caption.copyWith(fontSize: 10.sp),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Per-code card shown inside the DTC bottom sheet ──────────────────────────

class _DtcDetailCard extends StatefulWidget {
  const _DtcDetailCard({
    required this.code,
    required this.repo,
    required this.langCode,
    required this.isArabic,
    this.module,
    this.maker,
  });

  final String code;
  final DtcRepository repo;
  final String langCode;
  final bool isArabic;

  /// The module the code was read from, when it was not the standard scan.
  final VehicleModule? module;

  /// The car's maker (a `VehicleProfile.id`), when known.
  final String? maker;

  @override
  State<_DtcDetailCard> createState() => _DtcDetailCardState();
}

class _DtcDetailCardState extends State<_DtcDetailCard> {
  String? _enDesc;
  String? _arDesc;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final en = await widget.repo.getDtcDescription(widget.code, languageCode: 'en');
    String? ar;
    if (widget.isArabic) {
      ar = await widget.repo.getDtcDescription(widget.code, languageCode: 'ar');
    }
    if (!mounted) return;
    setState(() {
      _enDesc = en; // null → localized "no description" at build time
      _arDesc = ar;
      _loading = false;
    });
  }

  /// Whether the details screen can explain this code: a well-formed
  /// trouble code, or any code whose module is known.
  bool get _explainable => widget.module != null || hasCodeDetail(widget.code);

  void _openExplanation() {
    openCodeDetail(
      context,
      code: widget.code,
      description: (widget.isArabic ? _arDesc : null) ?? _enDesc,
      module: widget.module,
      maker: widget.maker,
    );
  }

  void _openYoutube() {
    final query = Uri.encodeComponent('${widget.code} car fix how to');
    final url = Uri.parse('https://www.youtube.com/results?search_query=$query');
    launchUrl(url, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    // A maker's own numbering ("930A12") is in no public list: say what it
    // is rather than "no description".
    final makerCode = !RegExp(r'^[PCBU][0-9A-F]{4}').hasMatch(widget.code);
    final en =
        _enDesc ??
        context.tr(makerCode ? 'dtc_maker_code' : 'dtc_no_description');
    final showAr = widget.isArabic && _arDesc != null && _arDesc != _enDesc;
    return Padding(
      padding: EdgeInsets.only(bottom: 12.h),
      child: KitCard(
        padding: EdgeInsets.all(14.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Code + YouTube link
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.code,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.start,
                    style: AppTextStyles.headline.copyWith(fontSize: 18.sp),
                  ),
                ),
                SizedBox(width: 8.w),
                Semantics(
                  button: true,
                  link: true,
                  child: Material(
                    color: Colors.transparent,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _openYoutube,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: 40.r),
                        child: Center(
                          widthFactor: 1,
                          child: KitChip(
                            context.tr('dash_youtube_fix'),
                            tone: KitTone.crit,
                            icon: Icons.play_circle_outline_rounded,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 8.h),
            // Description
            if (_loading)
              Row(
                children: [
                  SizedBox.square(
                    dimension: 14.r,
                    child: const CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.accentCyan,
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Text(
                    context.tr('dash_loading_desc'),
                    style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                  ),
                ],
              )
            else ...[
              // Arabic UI: the Arabic description first, the English
              // original under it; otherwise just the English one.
              if (showAr) ...[
                Text(
                  _arDesc!,
                  style: AppTextStyles.label.copyWith(
                    fontWeight: FontWeight.w400,
                    height: 1.6,
                  ),
                ),
                SizedBox(height: 8.h),
                const Divider(color: KitColors.line, height: 1),
                SizedBox(height: 8.h),
              ],
              Text(
                en,
                textDirection: _enDesc != null ? TextDirection.ltr : null,
                style: AppTextStyles.label.copyWith(
                  fontWeight: FontWeight.w400,
                  height: 1.5,
                  color: showAr ? AppColors.textSecondary : AppColors.textLight,
                ),
              ),
            ],
            if (_explainable) ...[
              SizedBox(height: 6.h),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: Key('lamp_explain_${widget.code}'),
                  onPressed: _openExplanation,
                  icon: Icon(Icons.image_search_outlined, size: 18.r),
                  label: Text(context.tr('dtc_guide_open')),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.accentCyan,
                    padding: EdgeInsets.symmetric(horizontal: 4.w),
                    minimumSize: Size(0, 40.r),
                    textStyle: AppTextStyles.label.copyWith(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Arabic names for the countries [VinDecoder] reports (keyed by its English
/// name). Countries not listed fall back to the English name.
const Map<String, String> _arCountryNames = {
  'China': 'الصين',
  'Japan': 'اليابان',
  'South Korea': 'كوريا الجنوبية',
  'United States': 'الولايات المتحدة',
  'Canada': 'كندا',
  'Mexico': 'المكسيك',
  'Germany': 'ألمانيا',
  'United Kingdom': 'المملكة المتحدة',
  'France': 'فرنسا',
  'Italy': 'إيطاليا',
  'Spain': 'إسبانيا',
  'Portugal': 'البرتغال',
  'Netherlands': 'هولندا',
  'Belgium': 'بلجيكا',
  'Luxembourg': 'لوكسمبورغ',
  'Switzerland': 'سويسرا',
  'Austria': 'النمسا',
  'Czech Republic': 'التشيك',
  'Slovakia': 'سلوفاكيا',
  'Slovenia': 'سلوفينيا',
  'Hungary': 'المجر',
  'Poland': 'بولندا',
  'Romania': 'رومانيا',
  'Bulgaria': 'بلغاريا',
  'Serbia': 'صربيا',
  'Croatia': 'كرواتيا',
  'Greece': 'اليونان',
  'Russia': 'روسيا',
  'Belarus': 'بيلاروسيا',
  'Ukraine': 'أوكرانيا',
  'Sweden': 'السويد',
  'Norway': 'النرويج',
  'Finland': 'فنلندا',
  'Denmark': 'الدنمارك',
  'Ireland': 'أيرلندا',
  'Turkey': 'تركيا',
  'India': 'الهند',
  'Pakistan': 'باكستان',
  'Bangladesh': 'بنغلاديش',
  'Thailand': 'تايلاند',
  'Malaysia': 'ماليزيا',
  'Indonesia': 'إندونيسيا',
  'Philippines': 'الفلبين',
  'Vietnam': 'فيتنام',
  'Singapore': 'سنغافورة',
  'Taiwan': 'تايوان',
  'Hong Kong': 'هونغ كونغ',
  'Iran': 'إيران',
  'Iraq': 'العراق',
  'Israel': 'إسرائيل',
  'Jordan': 'الأردن',
  'Saudi Arabia': 'السعودية',
  'United Arab Emirates': 'الإمارات العربية المتحدة',
  'Uzbekistan': 'أوزبكستان',
  'Kazakhstan': 'كازاخستان',
  'Egypt': 'مصر',
  'Morocco': 'المغرب',
  'Algeria': 'الجزائر',
  'Tunisia': 'تونس',
  'Libya': 'ليبيا',
  'South Africa': 'جنوب أفريقيا',
  'Nigeria': 'نيجيريا',
  'Kenya': 'كينيا',
  'Australia': 'أستراليا',
  'New Zealand': 'نيوزيلندا',
  'Brazil': 'البرازيل',
  'Argentina': 'الأرجنتين',
  'Chile': 'تشيلي',
  'Colombia': 'كولومبيا',
};
