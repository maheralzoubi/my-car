// Screenshot gallery of every app screen, for comparing the implemented
// "presentation design" with the slide mockups in
// design/presentation/slide_N.png.
//
// Not part of the normal suite (it lives outside test/). Run with:
//
//   flutter test test_gallery
//
// Each screen is pumped at a real phone size (390x844, the app's ScreenUtil
// design size) in the app shell (dark theme, en / ar) with realistic data and
// saved, scrolled to the top, as
// design/presentation/app/<NN>_<screen>_<ar|en>.png at pixel ratio 2.
// Layout overflows and other framework errors are logged (prefixed
// "GALLERY") instead of failing, so every screen still gets a picture; Arabic
// captures also log visible English copy.

// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/app_services.dart';
import 'package:mycar/core/bloc/locale/locale_bloc.dart';
import 'package:mycar/core/constants/app_routes.dart';
import 'package:mycar/core/services/dtc_repository.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/modules/home/presentation/pages/authScreen/auth_screen.dart';
import 'package:mycar/modules/home/presentation/pages/connectionScreen/connection_screen.dart';
import 'package:mycar/modules/home/presentation/pages/dashboardScreen/dashboard_screen.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/code_detail_screen.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/diagnostic_codes_screen.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/solution_screen.dart';
import 'package:mycar/modules/home/presentation/pages/dtc_lookup_page.dart';
import 'package:mycar/modules/home/presentation/pages/historyScreen/history_screen.dart';
import 'package:mycar/modules/home/presentation/pages/liveGraphScreen/live_graph_screen.dart';
import 'package:mycar/modules/home/presentation/pages/maintenanceScreen/maintenance_screen.dart';
import 'package:mycar/modules/home/presentation/pages/modeSelectionScreen/mode_selection_screen.dart';
import 'package:mycar/modules/home/presentation/pages/parentModeScreen/parent_mode_screen.dart';
import 'package:mycar/modules/home/presentation/pages/profileScreen/edit_profile_screen.dart';
import 'package:mycar/modules/home/presentation/pages/profileScreen/profile_screen.dart';
import 'package:mycar/modules/home/presentation/pages/settingsScreen/dash_cam_settings_screen.dart';
import 'package:mycar/modules/home/presentation/pages/settingsScreen/settings_screen.dart';
import 'package:mycar/modules/home/presentation/pages/smartKeyScreen/smart_key_screen.dart';
import 'package:mycar/modules/home/presentation/pages/spalchScreen/spalch_screen.dart';
import 'package:mycar/modules/home/presentation/pages/videoTutorialsScreen/upload_video_screen.dart';
import 'package:mycar/modules/home/presentation/pages/videoTutorialsScreen/video_player_screen.dart';
import 'package:mycar/modules/home/presentation/pages/videoTutorialsScreen/video_tutorials_screen.dart';
import 'package:mycar/modules/roadside/data/models/driver_model.dart';
import 'package:mycar/modules/roadside/data/models/service_request.dart';
import 'package:mycar/modules/roadside/data/models/service_type.dart';
import 'package:mycar/modules/roadside/presentation/bloc/roadside_bloc.dart';
import 'package:mycar/modules/roadside/presentation/bloc/roadside_event.dart';
import 'package:mycar/modules/roadside/presentation/pages/location_picker_screen.dart';
import 'package:mycar/modules/roadside/presentation/pages/price_estimate_screen.dart';
import 'package:mycar/modules/roadside/presentation/pages/rating_screen.dart';
import 'package:mycar/modules/roadside/presentation/pages/request_history_screen.dart';
import 'package:mycar/modules/roadside/presentation/pages/roadside_home_screen.dart';
import 'package:mycar/modules/roadside/presentation/pages/searching_driver_screen.dart';
import 'package:mycar/modules/roadside/presentation/pages/tracking_screen.dart';

import '../test/flows/helpers/flow_harness.dart' show FakeBlePlatform, FakeMapsPlatform;
import '../test/helpers/fake_obd_adapter.dart';
import '../test/roadside/screens/roadside_screen_harness.dart'
    show
        GatedRoadsideRepository,
        setUpRoadsideTestEnvironment,
        seedEstimate,
        seedSearching,
        pushUpdate,
        settle;
import '../test/screens/helpers/screen_harness.dart';

// ── Output ────────────────────────────────────────────────────────────────────

final String _outDir = () {
  // `flutter test` runs with the package root as the working directory.
  return '${Directory.current.path}/design/presentation/app';
}();

void _markAllNeedsPaint(RenderObject r) {
  r.markNeedsPaint();
  r.visitChildren(_markAllNeedsPaint);
}

/// Saves the route showing [screen] (the repaint boundary above its
/// outermost Scaffold) as `<name>.png` at pixel ratio 2. Real shadows are
/// switched on for the capture.
Future<void> shot(WidgetTester tester, Type screen, String name) async {
  final scaffold = find
      .descendant(of: find.byType(screen), matching: find.byType(Scaffold))
      .first;
  debugDisableShadows = false;
  try {
    for (final view in tester.binding.renderViews) {
      _markAllNeedsPaint(view);
    }
    await tester.pump();
    RenderObject r = tester.renderObject(scaffold);
    final viewSize = tester.view.physicalSize / tester.view.devicePixelRatio;
    // The nearest boundary that covers the whole screen (the route's).
    while (r is! RenderRepaintBoundary ||
        (r.size.width < viewSize.width - 0.5 ||
            r.size.height < viewSize.height - 0.5)) {
      r = r.parent!;
    }
    final boundary = r;
    await tester.runAsync(() async {
      final img = await boundary.toImage(pixelRatio: 2);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      final f = File('$_outDir/$name.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(bytes!.buffer.asUint8List());
      img.dispose();
    });
  } finally {
    debugDisableShadows = true;
    for (final view in tester.binding.renderViews) {
      _markAllNeedsPaint(view);
    }
  }
  // ignore: avoid_print
  print('GALLERY saved $name.png');
}

/// Logs (instead of failing on) framework errors raised while capturing.
void _logErrors(String name) {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    final msg = details.exceptionAsString().split('\n').first;
    // ignore: avoid_print
    print('GALLERY [$name] ERROR: $msg');
  };
  addTearDown(() => FlutterError.onError = original);
}

void _reportEnglish(WidgetTester tester, String name, Locale l) {
  if (l != ar) return;
  final leaks = englishLeaks(
    tester,
    allow: {'rpm', 'kpa', 'stft', 'ltft', 'maf', 'egr', 'mil', 'elm327'},
  );
  if (leaks.isNotEmpty) {
    // ignore: avoid_print
    print('GALLERY [$name] English in AR: ${leaks.join(' | ')}');
  }
}

/// Drains the error the binding would otherwise rethrow at the end.
void _drain(WidgetTester tester) {
  for (var e = tester.takeException(); e != null; e = tester.takeException()) {}
}

const _codec = StandardMethodCodec();

/// Plugins the dashboard alerts touch (sounds, notifications) just succeed.
void _stubPlugins() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.allMessagesHandler = (channel, mockHandler, message) {
    if (mockHandler != null) return mockHandler(message);
    if (channel.startsWith('xyz.luan/audioplayers') ||
        channel == 'dexterous.com/flutter/local_notifications') {
      final call = _codec.decodeMethodCall(message);
      return Future.value(
        _codec.encodeSuccessEnvelope(call.method == 'initialize' ? true : null),
      );
    }
    return null;
  };
  addTearDown(() => messenger.allMessagesHandler = null);
}

// ── Fixtures ──────────────────────────────────────────────────────────────────

const _dtcText = {
  'P0300': (
    'Random/Multiple Cylinder Misfire Detected',
    'إخفاق اشتعال عشوائي/متعدد الأسطوانات مكتشف',
  ),
  'P2187': (
    'System Too Lean at Idle Bank 1',
    'نظام خليط فقير جداً عند الخمول البنك 1',
  ),
  'P0171': ('System Too Lean (Bank 1)', 'نظام خليط فقير جداً (البنك 1)'),
  'P0420': (
    'Catalyst System Efficiency Below Threshold (Bank 1)',
    'نظام المحول الحفازي كفاءة أقل من الحد المسموح (البنك 1)',
  ),
};

/// Bundled-database descriptions, without asset I/O.
class _Repo extends FakeDtcRepository {
  @override
  Future<String?> getDtcDescription(
    String code, {
    String languageCode = 'en',
  }) async {
    final t = _dtcText[code];
    if (t == null) return null;
    return languageCode == 'ar' ? t.$2 : t.$1;
  }
}

/// Adapter with readiness monitors and a freeze frame, as a real car reports.
class _CarAdapter extends FakeOBDAdapter {
  @override
  String? get connectedDeviceName => isConnected ? 'OBDII' : null;

  @override
  Future<ReadinessResult> getReadinessMonitors() async => const ReadinessResult(
    milOn: true,
    dtcCount: 2,
    monitors: [
      ReadinessMonitor(name: 'Misfire', status: MonitorStatus.ready),
      ReadinessMonitor(name: 'Fuel System', status: MonitorStatus.ready),
      ReadinessMonitor(name: 'Components', status: MonitorStatus.ready),
      ReadinessMonitor(name: 'Catalyst', status: MonitorStatus.notReady),
      ReadinessMonitor(name: 'Evap System', status: MonitorStatus.ready),
      ReadinessMonitor(name: 'A/C System', status: MonitorStatus.notApplicable),
    ],
  );

  @override
  Future<Map<String, String>> getFreezeFrame() async => {
    'RPM': '850 rpm',
    'Speed': '0 km/h',
    'Coolant': '91°C',
  };
}

const _liveSample = OBDLiveData(
  rpm: 2150,
  speedKmh: 64,
  coolantTempC: 91,
  intakeAirTempC: 32,
  batteryVoltage: 13.9,
  throttlePct: 18,
  fuelLevelPct: 62,
  engineLoad: 38,
  mapKpa: 42,
  timingAdvanceDeg: 12,
  fuelTrimShortPct: 1.5,
  fuelTrimLongPct: -2,
  oilTempC: 95,
  o2B1S1Voltage: 0.62,
);

Future<void> _session(Locale l) async {
  FlutterSecureStorage.setMockInitialValues({
    'auth_token': 'gallery-token',
    'auth_user_id': 'u1',
    'auth_role': 'customer',
    'auth_name': l == ar ? 'أحمد خالد' : 'Ahmad Khaled',
    'auth_email': 'ahmad.khaled@example.com',
    'auth_phone': '+962791234567',
  });
  await AppServices.instance.session.load();
}

// ── Roadside fixtures ─────────────────────────────────────────────────────────

String _address(Locale l) =>
    l == ar ? 'شارع العليا، الرياض' : 'Olaya St, Riyadh';

DriverModel _driver(Locale l) => DriverModel(
  id: 'drv-1',
  name: l == ar ? 'أحمد الراشدي' : 'Ahmed Al-Rashidi',
  phone: '+966501234567',
  rating: 4.9,
  totalJobs: 1243,
  vehicleType: l == ar ? 'شاحنة سطحة' : 'Flatbed Carrier',
  vehiclePlate: 'ABC 1234',
  avatarInitials: l == ar ? 'أر' : 'AA',
  distanceKm: 1.2,
);

ServiceRequest _request(
  Locale l, {
  String id = 'req-1',
  RequestStatus status = RequestStatus.searching,
  ServiceType type = ServiceType.flatbedTowing,
  DriverModel? driver,
  LatLng? driverLocation,
  bool cash = false,
  DateTime? at,
  double price = 165,
}) => ServiceRequest(
  id: id,
  serviceType: type,
  customerLocation: const LatLng(24.7136, 46.6753),
  customerAddress: _address(l),
  estimatedPrice: price,
  estimatedMinutes: 15,
  status: status,
  assignedDriver: driver,
  driverLocation: driverLocation,
  createdAt: at ?? DateTime.utc(2026, 10, 1, 10),
  cashCollected: cash,
);

/// Pumps [screen] pushed over a launcher (back button has somewhere to go)
/// with [bloc] provided above the app, as in `App`.
Future<void> _pumpRoadside(
  WidgetTester tester,
  RoadsideBloc bloc,
  Widget screen,
  Locale l,
) async {
  // Phone size, map platform views, geolocator "denied"; no status bar inset
  // (like every other capture).
  setUpRoadsideTestEnvironment(tester);
  tester.view.resetPadding();
  tester.view.resetViewPadding();
  setPhoneSurface(tester);
  await tester.pumpWidget(
    BlocProvider<RoadsideBloc>.value(
      value: bloc,
      child: buildHarness(screen, locale: l, pushed: true),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await settle(tester);
}

// ── Gallery ───────────────────────────────────────────────────────────────────

typedef _Body = Future<void> Function(WidgetTester tester, Locale l);

void _screen(String id, Type type, _Body body) {
  for (final l in [ar, en]) {
    final name = '${id}_${l.languageCode}';
    testWidgets(name, (tester) async {
      _logErrors(name);
      _stubPlugins();
      // A fresh, unconnected OBD service per capture (no data carried over).
      final idle = FakeOBDAdapter();
      addTearDown(idle.dispose);
      OBDService.setTestAdapter(idle);
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await body(tester, l);
      _reportEnglish(tester, name, l);
      await shot(tester, type, name);
      _drain(tester);
      if (OBDService.instance.isInitialized) {
        await OBDService.instance.disconnect();
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 10));
      _drain(tester);
    });
  }
}

Future<FakeOBDAdapter> _connect(
  WidgetTester tester, {
  List<String> dtcs = const [],
}) async {
  final fake = _CarAdapter()..dtcsToReturn = List.of(dtcs);
  addTearDown(fake.dispose);
  OBDService.setTestAdapter(fake);
  await OBDService.instance.initialize(MockBluetoothDevice());
  return fake;
}

Future<void> _dashboardConnected(
  WidgetTester tester,
  Locale l, {
  List<String> dtcs = const ['P0420'],
}) async {
  final fake = await _connect(tester, dtcs: dtcs);
  await pumpScreen(tester, const DashboardScreen(), locale: l);
  await tester.pump(const Duration(seconds: 1));
  // A couple of minutes of live data so the trip computer has numbers.
  for (var i = 0; i < 40; i++) {
    fake.emitLiveData(_liveSample);
    await tester.pump(const Duration(milliseconds: 500));
  }
  await tester.pump(const Duration(seconds: 1));
}

Map<String, dynamic> _detailArgs(Locale l) {
  final t = _dtcText['P0300']!;
  final title = l == ar ? t.$2 : t.$1;
  return {
    'code': 'P0300',
    'title': title,
    'title_ar': title,
    'severity': 'critical',
    'system': 'Engine',
    'system_ar': tr('engine', l),
    'description': title,
    'description_ar': title,
    'pending': false,
  };
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    GoogleMapsFlutterPlatform.instance = FakeMapsPlatform();
  });

  _screen('01_splash', SplashScreen, (tester, l) async {
    await pumpScreen(tester, const SplashScreen(), locale: l);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  });

  _screen('02_auth_login', AuthScreen, (tester, l) async {
    await pumpScreen(tester, const AuthScreen(), locale: l);
    await tester.pump(const Duration(milliseconds: 600));
  });

  _screen('03_mode_selection', ModeSelectionScreen, (tester, l) async {
    await pumpScreen(tester, const ModeSelectionScreen(), locale: l);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  });

  _screen('04_connection', ConnectionScreen, (tester, l) async {
    FakeBlePlatform.install(
      devices: {
        '00:1D:A5:68:98:8B': 'OBDII',
        '00:1D:A5:02:11:7C': 'V-LINK',
        'AA:BB:CC:DD:EE:FF': 'JBL Flip 5',
      },
    );
    final fake = FakeOBDAdapter()
      ..adapterInfo = const OBDAdapterInfo(
        version: 'ELM327 v1.5',
        protocol: 'ISO 15765-4 (CAN 11/500)',
      );
    addTearDown(fake.dispose);
    OBDService.setTestAdapter(fake);
    await pumpScreen(tester, const ConnectionScreen(), locale: l);
    for (var i = 0; i < 50 && find.text('OBDII').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('OBDII'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('05_dashboard_connected', DashboardScreen, (tester, l) async {
    await _dashboardConnected(tester, l);
  });

  _screen('06_dashboard_disconnected', DashboardScreen, (tester, l) async {
    await pumpScreen(tester, const DashboardScreen(), locale: l);
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('07_dashboard_warning_lights', DashboardScreen, (tester, l) async {
    await _dashboardConnected(tester, l);
    final title = find.text(tr('warning_lights', l));
    await tester.ensureVisible(title);
    await tester.pump();
    // ensureVisible puts the title on the top edge; leave a little margin.
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 40),
    );
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('08_diagnostic_codes', DiagnosticCodesScreen, (tester, l) async {
    await _connect(tester, dtcs: ['P0300', 'P2187', '~P0171']);
    await pumpScreen(
      tester,
      DiagnosticCodesScreen(repository: _Repo()),
      locale: l,
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
  });

  _screen('09_code_detail', CodeDetailScreen, (tester, l) async {
    await pumpScreen(
      tester,
      CodeDetailScreen(code: _detailArgs(l)),
      locale: l,
      pushed: true,
    );
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('10_solution', SolutionScreen, (tester, l) async {
    await pumpScreen(
      tester,
      SolutionScreen(code: _detailArgs(l)),
      locale: l,
      pushed: true,
    );
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('11_dtc_lookup', DtcLookupPage, (tester, l) async {
    DtcRepository.resetCaches();
    await pumpScreen(tester, const DtcLookupPage(), locale: l, pushed: true);
    await tester.enterText(find.byType(TextField), 'P0420');
    await tester.pump();
    await tester.tap(find.text(tr('dtc_get_description', l)));
    // The bundled database is a real asset read.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 500));
  });

  _screen('12_live_graph', LiveGraphScreen, (tester, l) async {
    final fake = await _connect(tester);
    await pumpScreen(tester, const LiveGraphScreen(), locale: l, pushed: true);
    for (var i = 0; i < 40; i++) {
      final t = i / 39;
      fake.emitLiveData(
        OBDLiveData(
          rpm: 900 + 2600 * t + 300 * ((i % 5) - 2) / 2,
          speedKmh: 10 + 70 * t + 4 * ((i % 3) - 1),
          coolantTempC: 82 + 9 * t,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('13_maintenance', MaintenanceScreen, (tester, l) async {
    final now = DateTime.now();
    Map<String, dynamic> logged(double km, int daysAgo) => {
      'lastMileageKm': km,
      'lastServiceDate': now
          .subtract(Duration(days: daysAgo))
          .toIso8601String(),
      'notes': '',
    };
    SharedPreferences.setMockInitialValues({
      'maintenance_v1':
          '{"oil":${_json(logged(78000, 150))},'
          '"tires":${_json(logged(74450, 120))},'
          '"air":${_json(logged(70000, 200))},'
          '"brakes":${_json(logged(75000, 90))},'
          '"coolant":${_json(logged(60000, 400))},'
          '"spark":${_json(logged(70000, 200))},'
          '"belt":${_json(logged(40000, 700))}}',
      'maintenance_mileage_v1': 84300.0,
    });
    await pumpScreen(tester, const MaintenanceScreen(), locale: l, pushed: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('14_history', HistoryScreen, (tester, l) async {
    final now = DateTime.now();
    Map<String, dynamic> e(Duration ago, double km, List<String> codes) => {
      'scannedAt': now.subtract(ago).toIso8601String(),
      'mileageKm': km,
      'codes': codes,
    };
    SharedPreferences.setMockInitialValues({
      'dtc_history_v1': _json([
        e(const Duration(days: 10), 83100, ['P0420']),
        e(const Duration(hours: 1), 84300, []),
        e(const Duration(days: 1, hours: 2), 84150, ['P0300', '~P0171']),
        e(const Duration(days: 24), 81900, []),
      ]),
    });
    await pumpScreen(tester, const HistoryScreen(), locale: l, pushed: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  });

  // ── Roadside ──

  _screen('15_roadside_home', RoadsideHomeScreen, (tester, l) async {
    final bloc = RoadsideBloc(GatedRoadsideRepository());
    addTearDown(bloc.close);
    await _pumpRoadside(tester, bloc, const RoadsideHomeScreen(), l);
  });

  _screen('16_location_picker', LocationPickerScreen, (tester, l) async {
    final bloc = RoadsideBloc(GatedRoadsideRepository());
    addTearDown(bloc.close);
    bloc.add(const SelectService(ServiceType.flatbedTowing));
    await tester.pump();
    await _pumpRoadside(tester, bloc, const LocationPickerScreen(), l);
  });

  _screen('17_price_estimate', PriceEstimateScreen, (tester, l) async {
    // Backend quote for a flatbed tow: base 150 + distance 15.
    final bloc = RoadsideBloc(GatedRoadsideRepository()..price = 165);
    addTearDown(bloc.close);
    await seedEstimate(
      tester,
      bloc,
      type: ServiceType.flatbedTowing,
      address: _address(l),
    );
    await _pumpRoadside(tester, bloc, const PriceEstimateScreen(), l);
  });

  _screen('18_searching_driver', SearchingDriverScreen, (tester, l) async {
    final repo = GatedRoadsideRepository()..createResult = _request(l);
    final bloc = RoadsideBloc(repo);
    addTearDown(bloc.close);
    await seedSearching(tester, bloc, type: ServiceType.flatbedTowing);
    await _pumpRoadside(tester, bloc, const SearchingDriverScreen(), l);
  });

  _screen('19_tracking', TrackingScreen, (tester, l) async {
    final repo = GatedRoadsideRepository()..createResult = _request(l);
    final bloc = RoadsideBloc(repo);
    addTearDown(bloc.close);
    await seedSearching(tester, bloc, type: ServiceType.flatbedTowing);
    await pushUpdate(
      tester,
      repo,
      _request(
        l,
        status: RequestStatus.driverEnRoute,
        driver: _driver(l),
        driverLocation: const LatLng(24.7225, 46.6753),
      ),
    );
    await _pumpRoadside(tester, bloc, const TrackingScreen(), l);
  });

  _screen('20_rating', RatingScreen, (tester, l) async {
    final repo = GatedRoadsideRepository()..createResult = _request(l);
    final bloc = RoadsideBloc(repo);
    addTearDown(bloc.close);
    await seedSearching(tester, bloc, type: ServiceType.flatbedTowing);
    await pushUpdate(
      tester,
      repo,
      _request(
        l,
        status: RequestStatus.completed,
        driver: _driver(l),
        cash: true,
      ),
    );
    await _pumpRoadside(tester, bloc, const RatingScreen(), l);
  });

  _screen('21_request_history', RequestHistoryScreen, (tester, l) async {
    final repo = GatedRoadsideRepository()
      ..history = [
        _request(
          l,
          id: 'r1',
          status: RequestStatus.completed,
          type: ServiceType.flatbedTowing,
          driver: _driver(l),
          at: DateTime(2026, 11, 2, 18, 40),
        ),
        _request(
          l,
          id: 'r2',
          status: RequestStatus.completed,
          type: ServiceType.batteryJump,
          driver: _driver(l),
          at: DateTime(2026, 10, 14, 9, 5),
          price: 35,
        ),
        _request(
          l,
          id: 'r3',
          status: RequestStatus.cancelled,
          type: ServiceType.fuelDelivery,
          at: DateTime(2026, 9, 27, 22, 15),
          price: 25,
        ),
      ];
    final bloc = RoadsideBloc(repo);
    addTearDown(bloc.close);
    await _pumpRoadside(tester, bloc, const RequestHistoryScreen(), l);
  });

  // ── Account & extras ──

  _screen('22_settings', SettingsScreen, (tester, l) async {
    await _session(l);
    final localeBloc = LocaleBloc();
    addTearDown(localeBloc.close);
    setPhoneSurface(tester);
    await tester.pumpWidget(
      BlocProvider<LocaleBloc>.value(
        value: localeBloc,
        child: buildHarness(const SettingsScreen(), locale: l, pushed: true),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('23_profile', ProfileScreen, (tester, l) async {
    await _session(l);
    SharedPreferences.setMockInitialValues({
      'dtc_history_v1': _json([
        for (var i = 0; i < 12; i++)
          {
            'scannedAt': DateTime(2026, 9, 1 + i * 5).toIso8601String(),
            'mileageKm': 80000.0 + i * 350,
            'codes': i % 3 == 0 ? ['P0420'] : <String>[],
          },
      ]),
    });
    await pumpScreen(tester, const ProfileScreen(), locale: l, pushed: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('24_edit_profile', EditProfileScreen, (tester, l) async {
    await _session(l);
    await pumpScreen(
      tester,
      const EditProfileScreen(),
      locale: l,
      pushed: true,
    );
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('25_dash_cam', DashCamSettingsScreen, (tester, l) async {
    await pumpScreen(
      tester,
      const DashCamSettingsScreen(),
      locale: l,
      pushed: true,
    );
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('26_parent_mode', ParentModeScreen, (tester, l) async {
    await pumpScreen(tester, const ParentModeScreen(), locale: l, pushed: true);
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('27_smart_key', SmartKeyScreen, (tester, l) async {
    await pumpScreen(tester, const SmartKeyScreen(), locale: l, pushed: true);
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('28_video_tutorials', VideoTutorialsScreen, (tester, l) async {
    await pumpScreen(
      tester,
      const VideoTutorialsScreen(),
      locale: l,
      pushed: true,
    );
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('29_video_player', VideoPlayerScreen, (tester, l) async {
    await pumpScreen(
      tester,
      const VideoTutorialsScreen(),
      locale: l,
      routes: {
        AppRoutes.videoPlayer: (ctx) => VideoPlayerScreen(
          tutorial:
              ModalRoute.of(ctx)!.settings.arguments! as Map<String, dynamic>,
        ),
      },
    );
    await tester.pump(const Duration(seconds: 1));
    final list = find.byWidgetPredicate(
      (w) => w is ListView && w.scrollDirection == Axis.vertical,
    );
    final firstTitle = find
        .descendant(
          of: list,
          matching: find.byWidgetPredicate((w) => w is Text && w.maxLines == 2),
        )
        .first;
    await tester.tap(firstTitle);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  });

  _screen('30_upload_video', UploadVideoScreen, (tester, l) async {
    await pumpScreen(tester, const UploadVideoScreen(), locale: l, pushed: true);
    await tester.pump(const Duration(seconds: 1));
  });
}

String _json(Object o) => const JsonEncoder().convert(o);
