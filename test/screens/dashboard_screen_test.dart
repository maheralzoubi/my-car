import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/constants/app_colors.dart';
import 'package:mycar/core/constants/app_routes.dart';
import 'package:mycar/core/localization/app_localizations.dart';
import 'package:mycar/core/services/maintenance_service.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/core/services/trip_service.dart';
import 'package:mycar/core/ui_kit/ui_kit.dart';
import 'package:mycar/modules/home/presentation/pages/dashboardScreen/dashboard_screen.dart';
import 'package:mycar/modules/home/presentation/pages/dashboardScreen/obd_gauge.dart';

import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart';

/// [FakeOBDAdapter] whose readiness reply says compression ignition (diesel).
class _DieselFakeAdapter extends FakeOBDAdapter {
  @override
  Future<ReadinessResult> getReadinessMonitors() async => const ReadinessResult(
    milOn: false,
    dtcCount: 0,
    monitors: [],
    compressionIgnition: true,
  );
}

/// [FakeOBDAdapter] whose readiness reply says the MIL is on.
class _MilOnFakeAdapter extends FakeOBDAdapter {
  @override
  Future<ReadinessResult> getReadinessMonitors() async =>
      const ReadinessResult(milOn: true, dtcCount: 1, monitors: []);
}

/// [FakeOBDAdapter] that also reports a VIN.
class _VinFakeAdapter extends FakeOBDAdapter {
  _VinFakeAdapter(this.vin);
  final String vin;

  @override
  Future<String?> getVin() async => vin;
}

Widget _wrap(Widget child) {
  return ScreenUtilInit(
    designSize: const Size(390, 844),
    minTextAdapt: true,
    child: MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: child,
    ),
  );
}

/// When connected, initState kicks off OBD requests (DTC scan → readiness,
/// VIN) that each wait out OBDService's 300 ms settle delay. Advance fake time
/// past them so no timers are left pending when the test ends.
Future<void> _drainObdRequests(WidgetTester tester) =>
    tester.pump(const Duration(seconds: 1));

void main() {
  late FakeOBDAdapter fake;

  setUp(() {
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake);
  });

  tearDown(() {
    fake.dispose();
  });

  // ── Smoke ─────────────────────────────────────────────────────────────────

  testWidgets('DashboardScreen renders without crashing', (tester) async {
    await tester.pumpWidget(_wrap(const DashboardScreen()));
    await tester.pump();

    expect(find.byType(DashboardScreen), findsOneWidget);
  });

  // ── Static sections ───────────────────────────────────────────────────────

  testWidgets('shows Vehicle Health card', (tester) async {
    await tester.pumpWidget(_wrap(const DashboardScreen()));
    await tester.pump();

    expect(find.text('Vehicle Health'), findsOneWidget);
  });

  testWidgets('shows Warning Lights section', (tester) async {
    await tester.pumpWidget(_wrap(const DashboardScreen()));
    await tester.pump();

    expect(find.text('Warning Lights'), findsOneWidget);
  });

  testWidgets('shows Quick Scan button', (tester) async {
    await tester.pumpWidget(_wrap(const DashboardScreen()));
    await tester.pump();

    expect(find.text('Quick Scan'), findsOneWidget);
  });

  // ── Live data section ─────────────────────────────────────────────────────

  testWidgets('Live Data section shows -- when no data yet', (tester) async {
    await tester.pumpWidget(_wrap(const DashboardScreen()));
    await tester.pump();

    // Each tile shows '--' for its value until the first poll arrives.
    expect(find.text('--'), findsWidgets);
  });

  testWidgets('Live Data section updates when adapter emits data',
      (tester) async {
    await OBDService.instance.initialize(MockBluetoothDevice());

    await tester.pumpWidget(_wrap(const DashboardScreen()));
    await tester.pump();

    // Emit a snapshot from the fake adapter.
    fake.emitLiveData(const OBDLiveData(
      rpm: 3000,
      speedKmh: 90,
      coolantTempC: 95,
      throttlePct: 30,
      fuelLevelPct: 60,
    ));

    // Two pumps: first flushes the stream microtask, second rebuilds the frame.
    await tester.pump();
    await tester.pump();

    // RPM and speed are also mirrored in the Vehicle Health card's metric
    // grid, so scope the lookup to the Live Data arc gauges. The gauges
    // render whole numbers (decimals: 0).
    final rpmGauge = find.widgetWithText(OBDGauge, 'RPM');
    final speedGauge = find.widgetWithText(OBDGauge, 'Speed');
    expect(
      find.descendant(of: rpmGauge, matching: find.text('3000')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: speedGauge, matching: find.text('90')),
      findsOneWidget,
    );

    await _drainObdRequests(tester);
  });

  testWidgets('Live Data section shows green dot when OBD is initialized',
      (tester) async {
    await OBDService.instance.initialize(MockBluetoothDevice());
    await tester.pumpWidget(_wrap(const DashboardScreen()));
    await tester.pump();

    expect(find.text('Live Data'), findsOneWidget);
    // The connected indicator is a circular Container filled 0xFF00E676 in
    // the Live Data header row (the top "Connected" pill has its own dot, so
    // scope the search to that row).
    final liveDataHeader = find
        .ancestor(of: find.text('Live Data'), matching: find.byType(Row))
        .first;
    final greenDot = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).shape == BoxShape.circle &&
          (w.decoration as BoxDecoration).color == const Color(0xFF00E676),
    );
    expect(
      find.descendant(of: liveDataHeader, matching: greenDot),
      findsOneWidget,
    );

    await _drainObdRequests(tester);
  });

  // ── Wide-band O2 / diesel tiles ───────────────────────────────────────────

  /// Mounts the dashboard connected to [adapter], lets the readiness request
  /// (which tells diesel from petrol) finish, then emits [data].
  Future<void> showLive(
    WidgetTester tester,
    FakeOBDAdapter adapter,
    OBDLiveData data,
  ) async {
    OBDService.setTestAdapter(adapter);
    await OBDService.instance.initialize(MockBluetoothDevice());
    await tester.pumpWidget(_wrap(const DashboardScreen()));
    await tester.pump();
    await _drainObdRequests(tester);
    adapter.emitLiveData(data);
    await tester.pump();
    await tester.pump();
  }

  /// [f] restricted to the Live Data section (labels such as "Throttle" are
  /// also warning-light names further down the page).
  Finder live(Finder f) => find.descendant(
    of: find
        .ancestor(of: find.text('Live Data'), matching: find.byType(Column))
        .first,
    matching: f,
  );

  testWidgets('petrol: wide-band λ is shown in the O2 B1S1 tile when the '
      'narrow-band voltage is absent', (tester) async {
    await showLive(tester, fake, const OBDLiveData(lambdaB1S1: 0.984));

    expect(live(find.text('O2 B1S1')), findsOneWidget);
    expect(live(find.text('λ 0.98')), findsOneWidget);
    // Petrol layout unchanged.
    expect(live(find.text('Throttle')), findsOneWidget);
    expect(live(find.text('Timing')), findsOneWidget);
    expect(live(find.text('STFT B1')), findsOneWidget);
  });

  testWidgets('petrol: narrow-band voltage wins over λ', (tester) async {
    await showLive(
      tester,
      fake,
      const OBDLiveData(o2B1S1Voltage: 0.62, lambdaB1S1: 1.0),
    );

    // Value and unit are separate texts (same thin gap in every tile).
    expect(live(find.text('0.62')), findsOneWidget);
    expect(live(find.text('V')), findsWidgets);
    expect(live(find.textContaining('λ')), findsNothing);
  });

  testWidgets('diesel: pedal and rail pressure replace throttle / timing / '
      'fuel trims / empty O2 tiles', (tester) async {
    final diesel = _DieselFakeAdapter();
    addTearDown(diesel.dispose);
    await showLive(
      tester,
      diesel,
      const OBDLiveData(
        rpm: 800,
        acceleratorPedalPct: 14.9,
        fuelRailPressureKpa: 30000,
        oilTempC: 80,
      ),
    );

    expect(live(find.text('Pedal')), findsOneWidget);
    expect(live(find.text('14.9')), findsOneWidget);
    expect(live(find.text('Rail Press.')), findsOneWidget);
    expect(live(find.text('30.0')), findsOneWidget);
    expect(live(find.text('80')), findsOneWidget);
    expect(live(find.text('°C')), findsWidgets);
    expect(live(find.text('Throttle')), findsNothing);
    expect(live(find.text('Timing')), findsNothing);
    expect(live(find.text('STFT B1')), findsNothing);
    expect(live(find.text('O2 B1S1')), findsNothing);
  });

  testWidgets('diesel reporting a wide-band sensor keeps the O2 row', (
    tester,
  ) async {
    final diesel = _DieselFakeAdapter();
    addTearDown(diesel.dispose);
    await showLive(tester, diesel, const OBDLiveData(lambdaB1S1: 1.85));

    expect(live(find.text('O2 B1S1')), findsOneWidget);
    expect(live(find.text('λ 1.85')), findsOneWidget);
  });

  testWidgets('petrol without a throttle PID but with 0149 shows the pedal', (
    tester,
  ) async {
    await showLive(tester, fake, const OBDLiveData(acceleratorPedalPct: 20));

    expect(live(find.text('Pedal')), findsOneWidget);
    expect(live(find.text('Throttle')), findsNothing);
    expect(live(find.text('Timing')), findsOneWidget);
  });

  // ── startPolling / stopPolling lifecycle ──────────────────────────────────

  testWidgets('startPolling is called in initState when adapter initialized',
      (tester) async {
    await OBDService.instance.initialize(MockBluetoothDevice());

    await tester.pumpWidget(_wrap(const DashboardScreen()));
    await tester.pump();

    // Checked before any time elapses, so this can only come from initState's
    // startPolling (OBDService re-starts polling after each request too).
    expect(fake.startLiveDataCalled, isTrue);

    await _drainObdRequests(tester);
  });

  testWidgets('stopPolling is called when screen is disposed', (tester) async {
    await OBDService.instance.initialize(MockBluetoothDevice());

    await tester.pumpWidget(_wrap(const DashboardScreen()));
    await tester.pump();
    await _drainObdRequests(tester);

    // OBDService also stops polling around each request it makes on mount,
    // so reset the flag to observe only what dispose() does.
    fake.stopLiveDataCalled = false;

    // Replace with an empty widget to trigger dispose.
    await tester.pumpWidget(_wrap(const SizedBox.shrink()));

    expect(fake.stopLiveDataCalled, isTrue);
  });

  // ── Bottom nav ────────────────────────────────────────────────────────────

  testWidgets('bottom navigation bar has 5 items', (tester) async {
    await tester.pumpWidget(_wrap(const DashboardScreen()));
    await tester.pump();

    // Each nav item renders its label text.
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
    // 'History' also appears in the Recent Scans header button, so >= 1.
    expect(find.text('History'), findsWidgets);
    expect(find.text('Settings'), findsOneWidget);
  });

  // ══ Fixes: navigation, maintenance, localization, lamps, layout ══════════

  group('fixes', () {
    const cyan = AppColors.brandPrimary;
    const locales = [en, ar];

    setUpAll(loadAppFonts);

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      // Nothing due at the start of each test (the service is a singleton).
      await MaintenanceService.instance.setMileage(0);
    });

    /// Connects [adapter] and mounts the dashboard (optionally on top of a
    /// launcher page), then lets the on-connect requests finish.
    Future<void> mountConnected(
      WidgetTester tester, {
      Locale locale = en,
      FakeOBDAdapter? adapter,
      bool pushed = false,
      RecordingObserver? observer,
    }) async {
      final a = adapter ?? fake;
      OBDService.setTestAdapter(a);
      await OBDService.instance.initialize(MockBluetoothDevice());
      await pumpScreen(
        tester,
        const DashboardScreen(),
        locale: locale,
        pushed: pushed,
        observer: observer,
      );
      await tester.pump(const Duration(seconds: 1));
    }

    /// Pops the route on top of the dashboard (a [RouteStub]).
    Future<void> popStub(WidgetTester tester) async {
      Navigator.of(tester.element(find.byType(RouteStub))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    Future<void> systemBack(WidgetTester tester) async {
      final dynamic app = tester.state(find.byType(WidgetsApp));
      // ignore: avoid_dynamic_calls
      await app.didPopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    /// The warning-lamp tile labelled [key] (in the lamp grid).
    KitLampTile lamp(WidgetTester tester, String key, Locale locale) =>
        tester.widget<KitLampTile>(
          find.ancestor(
            of: find.descendant(
              of: find.byType(GridView),
              matching: find.text(tr(key, locale)),
            ),
            matching: find.byType(KitLampTile),
          ),
        );

    /// Whether the lamp [key] is lit (warning or critical).
    bool lit(WidgetTester tester, String key, Locale locale) => {
      LampState.warn,
      LampState.crit,
    }.contains(lamp(tester, key, locale).state);

    Color? iconColor(WidgetTester tester, IconData icon) =>
        tester.widget<Icon>(find.byIcon(icon).last).color;

    for (final locale in locales) {
      final lang = locale.languageCode;

      // ── 1. Adapter screen from the connected header ──

      testWidgets('[$lang] connected header opens the adapter screen; '
          'disconnecting there brings back the connect banner', (
        tester,
      ) async {
        await mountConnected(tester, locale: locale);
        expect(find.text(tr('dash_manage_adapter', locale)), findsOneWidget);

        await tester.tap(find.text(tr('connected', locale)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('route:${AppRoutes.connectionscreen}'), findsOneWidget);

        await OBDService.instance.disconnect();
        await popStub(tester);
        expect(find.text(tr('obd_not_connected', locale)), findsOneWidget);
        expect(find.text(tr('connected', locale)), findsNothing);
        await unmount(tester);
      });

      testWidgets('[$lang] switching adapters from the header restarts the '
          'session (DTC scan) on return', (tester) async {
        await mountConnected(tester, locale: locale);
        await tester.tap(find.text('FakeAdapter'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('route:${AppRoutes.connectionscreen}'), findsOneWidget);

        // Another adapter is picked on the adapter screen.
        await OBDService.instance.disconnect();
        await OBDService.instance.initialize(MockBluetoothDevice());
        fake.getDtcsCalled = false;
        await popStub(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(fake.getDtcsCalled, isTrue);
        expect(find.text(tr('connected', locale)), findsOneWidget);
        await unmount(tester);
      });

      // ── 2. Back returns to the screen that pushed the dashboard ──

      testWidgets('[$lang] back pops to the hub and stops polling but keeps '
          'the link', (tester) async {
        await mountConnected(tester, locale: locale, pushed: true);
        fake.stopLiveDataCalled = false;

        await systemBack(tester);
        expect(find.text(launcherText), findsOneWidget);
        expect(find.byType(DashboardScreen), findsNothing);
        expect(find.text(tr('press_back_to_exit', locale)), findsNothing);
        expect(fake.stopLiveDataCalled, isTrue);
        expect(OBDService.instance.isInitialized, isTrue);
        await unmount(tester);
      });

      testWidgets('[$lang] as the root route, back asks to press again to '
          'exit', (tester) async {
        await pumpScreen(tester, const DashboardScreen(), locale: locale);
        await systemBack(tester);
        expect(find.byType(DashboardScreen), findsOneWidget);
        expect(find.text(tr('press_back_to_exit', locale)), findsOneWidget);
        await unmount(tester);
      });

      // ── 3. Bottom-nav highlight ──

      testWidgets('[$lang] returning from a tab screen re-selects Home', (
        tester,
      ) async {
        await pumpScreen(tester, const DashboardScreen(), locale: locale);
        expect(iconColor(tester, Icons.home), cyan);

        await tester.tap(find.byIcon(Icons.vpn_key));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('route:${AppRoutes.smartKey}'), findsOneWidget);

        await popStub(tester);
        expect(iconColor(tester, Icons.home), cyan);
        expect(iconColor(tester, Icons.vpn_key), isNot(cyan));
        await unmount(tester);
      });

      // ── 4 + 5. Maintenance entry point and due banner refresh ──

      testWidgets('[$lang] fresh dashboard links to the maintenance tracker',
          (tester) async {
        await pumpScreen(tester, const DashboardScreen(), locale: locale);
        expect(MaintenanceService.instance.dueCount, 0);
        expect(find.byIcon(Icons.build_outlined), findsNothing);

        await tapVisible(tester, find.text(tr('maintenance_tracker', locale)));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('route:${AppRoutes.maintenance}'), findsOneWidget);
        await unmount(tester);
      });

      testWidgets('[$lang] disconnected dashboard: the due banner follows '
          'changes made in the tracker', (tester) async {
        final svc = MaintenanceService.instance;
        await pumpScreen(tester, const DashboardScreen(), locale: locale);
        await tester.pump();
        expect(find.byIcon(Icons.build_outlined), findsNothing);

        // In the tracker: log the first item, then drive a full interval.
        await tapVisible(tester, find.text(tr('maintenance_tracker', locale)));
        await tester.pump(const Duration(milliseconds: 600));
        final item = svc.items.first;
        await svc.logService(item.id);
        await svc.setMileage(item.intervalKm.toDouble());
        expect(svc.dueCount, 1);
        await popStub(tester);

        final banner = find.text(
          tr('dash_maintenance_due_one', locale).replaceAll('{n}', '1'),
        );
        expect(banner, findsOneWidget);
        expect(find.byIcon(Icons.build_outlined), findsOneWidget);
        expect(lit(tester, 'service', locale), isTrue);

        // Back in the tracker: service it again → banner and lamp clear.
        await tapVisible(tester, banner);
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('route:${AppRoutes.maintenance}'), findsOneWidget);
        await svc.logService(item.id);
        expect(svc.dueCount, 0);
        await popStub(tester);
        expect(find.byIcon(Icons.build_outlined), findsNothing);
        expect(lit(tester, 'service', locale), isFalse);
        await unmount(tester);
      });

      // ── 6. Localized labels ──

      testWidgets('[$lang] live tiles, gauges, health and trip card are '
          'localized', (tester) async {
        await mountConnected(tester, locale: locale);
        fake.emitLiveData(const OBDLiveData(
          rpm: 2100,
          speedKmh: 64,
          coolantTempC: 90,
          intakeAirTempC: 30,
          batteryVoltage: 14.1,
          throttlePct: 18,
          fuelLevelPct: 55,
          engineLoad: 35,
          mapKpa: 40,
          timingAdvanceDeg: 12,
          fuelTrimShortPct: 1.5,
          fuelTrimLongPct: -2,
          oilTempC: 95,
          o2B1S1Voltage: 0.6,
        ));
        await tester.pump();
        await tester.pump();

        expect(
          find.widgetWithText(OBDGauge, tr('dash_speed', locale)),
          findsOneWidget,
        );
        for (final key in [
          'dash_coolant', 'dash_air_temp', 'battery', 'throttle', 'fuel',
          'dash_engine_load', 'dash_map', 'dash_oil_temp',
          'dash_trip_computer', 'dash_distance', 'dash_time',
          'dash_avg_speed', 'dash_fuel_used', 'dash_efficiency',
          'drive_score', 'dash_reset',
        ]) {
          expect(find.text(tr(key, locale)), findsWidgets, reason: key);
        }
        // Health card: score ring + its label.
        expect(find.text(tr('dash_health_excellent', locale)), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(KitHealthRing),
            matching: find.text('100'),
          ),
          findsOneWidget,
        );
        expect(find.text(tr('dash_drive_eco', locale)), findsOneWidget);

        if (lang == 'ar') {
          final leaks = englishLeaks(tester, allow: {
            // Units, sensor acronyms and the adapter's own name.
            'rpm', 'kpa', 'stft', 'ltft', 'maf', 'egr', 'mil', 'fakeadapter',
          });
          expect(leaks, isEmpty, reason: leaks.join(' | '));
        } else {
          expect(find.widgetWithText(OBDGauge, 'Speed'), findsOneWidget);
          expect(find.text('Trip Computer'), findsOneWidget);
        }
        await unmount(tester);
      });

      testWidgets('[$lang] disconnected health card is localized', (
        tester,
      ) async {
        await pumpScreen(tester, const DashboardScreen(), locale: locale);
        expect(find.text(tr('dash_connect_for_health', locale)), findsOneWidget);
        expect(find.text(tr('dash_speed', locale)), findsWidgets);
        expect(find.text(tr('dash_coolant', locale)), findsWidgets);
        await unmount(tester);
      });

      testWidgets('[$lang] VIN card country is localized', (tester) async {
        final changan = _VinFakeAdapter('LS5A3DKE0NA000001');
        addTearDown(changan.dispose);
        await mountConnected(tester, locale: locale, adapter: changan);
        final country = lang == 'ar' ? 'الصين' : 'China';
        expect(find.textContaining('$country  •  VIN:'), findsOneWidget);
        if (lang == 'ar') expect(find.textContaining('China'), findsNothing);
        await unmount(tester);
      });

      testWidgets('[$lang] VIN country without an Arabic name falls back to '
          'English', (tester) async {
        // AJ… = Ivory Coast (ISO 3780), not in the Arabic table.
        final ivory = _VinFakeAdapter('AJ1AAAAA0NA000001');
        addTearDown(ivory.dispose);
        await mountConnected(tester, locale: locale, adapter: ivory);
        expect(find.textContaining('Ivory Coast  •  VIN:'), findsOneWidget);
        await unmount(tester);
      });

      // ── 6b. Lamps a standard OBD-II scan can't read ──

      testWidgets('[$lang] airbag / ABS are never shown as OK: with no codes '
          'they read "N/A" with an explanation; a reported B00 code still '
          'lights the airbag lamp', (tester) async {
        Finder na(String key) => find.byKey(ValueKey('dash_lamp_na_$key'));

        fake.dtcsToReturn = [];
        await mountConnected(tester, locale: locale);
        for (final key in ['airbag', 'abs', 'traction', 'steering', 'body']) {
          expect(na(key), findsOneWidget, reason: key);
        }
        expect(na('check_engine'), findsNothing);
        expect(
          find.byKey(const ValueKey('dash_lamps_limited_note')),
          findsOneWidget,
        );
        // Exactly those five read "N/A" (grey, not-readable tile, spoken
        // as N/A), and the legend says what grey means.
        final naTiles = tester
            .widgetList<KitLampTile>(find.byType(KitLampTile))
            .where((t) => t.state == LampState.unavailable)
            .toList();
        expect(naTiles, hasLength(5));
        for (final t in naTiles) {
          expect(t.semanticsValue, tr('dash_lamp_na', locale));
        }
        expect(find.text(tr('dash_lamp_na', locale)), findsOneWidget);
        expect(lit(tester, 'airbag', locale), isFalse);
        expect(
          lamp(tester, 'airbag', locale).state,
          LampState.unavailable,
          reason: 'never OK',
        );
        expect(lamp(tester, 'check_engine', locale).state, LampState.ok);

        // Tapping an N/A lamp explains why instead of doing nothing.
        await tester.ensureVisible(na('airbag'));
        await tester.tap(na('airbag'));
        await tester.pump();
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text(tr('dash_lamps_limited_body', locale)),
          ),
          findsOneWidget,
        );
        await unmount(tester);

        await OBDService.instance.disconnect();
        fake.dtcsToReturn = ['B0012'];
        await mountConnected(tester, locale: locale);
        expect(lit(tester, 'airbag', locale), isTrue);
        expect(na('airbag'), findsNothing,
            reason: 'a lamp with a reported code is readable, not "N/A"');
        expect(na('abs'), findsOneWidget);
        await unmount(tester);
      });

      // ── 6c. Modules read on their own address (maker profile) ──

      testWidgets('[$lang] a module scan makes ABS / airbag readable: no '
          'codes → OK, its codes light the lamp; unread modules stay "N/A"', (
        tester,
      ) async {
        Finder na(String key) => find.byKey(ValueKey('dash_lamp_na_$key'));

        final toyota = FakeOBDAdapter()
          ..vinToReturn = 'JTDKN3DU0A0123456'
          ..moduleResults = const [
            ModuleScanResult(VehicleModule.abs, ModuleScanStatus.read, [
              'C1201',
              '~C0035',
            ]),
            ModuleScanResult(VehicleModule.airbag, ModuleScanStatus.read),
            ModuleScanResult(VehicleModule.steering, ModuleScanStatus.noReply),
          ];
        addTearDown(toyota.dispose);
        await mountConnected(tester, locale: locale, adapter: toyota);
        await tester.pump(const Duration(seconds: 1));

        expect(toyota.scannedProfile, VehicleProfile.toyota);
        // ABS: lit by the module's own (maker-specific) codes.
        expect(lit(tester, 'abs', locale), isTrue);
        expect(na('abs'), findsNothing);
        // Airbag: read and clean → a real OK.
        expect(lamp(tester, 'airbag', locale).state, LampState.ok);
        expect(na('airbag'), findsNothing);
        // Steering didn't answer, body isn't in the profile, traction is
        // never claimed from the ABS module.
        for (final key in ['steering', 'body', 'traction']) {
          expect(na(key), findsOneWidget, reason: key);
        }
        await unmount(tester);
      });

      testWidgets('[$lang] a module lamp offers to clear its own codes, '
          'warns first, and re-reads the module afterwards', (tester) async {
        final toyota = FakeOBDAdapter()
          ..vinToReturn = 'JTDKN3DU0A0123456'
          ..clearModuleResult = const CommandResult(CommandStatus.done)
          ..moduleResults = const [
            ModuleScanResult(VehicleModule.abs, ModuleScanStatus.read, [
              'C1201',
            ]),
          ];
        addTearDown(toyota.dispose);
        await mountConnected(tester, locale: locale, adapter: toyota);
        await tester.pump(const Duration(seconds: 1));

        // Open the ABS lamp's code sheet, from the lamp tile itself.
        final absTile = find.ancestor(
          of: find.descendant(
            of: find.byType(GridView),
            matching: find.text(tr('abs', locale)),
          ),
          matching: find.byType(KitLampTile),
        );
        await tester.ensureVisible(absTile);
        await tester.pump();
        await tester.tap(absTile);
        await tester.pump(const Duration(seconds: 1));

        expect(find.textContaining('C1201'), findsWidgets);
        // The button itself, not its label: the label sits inside a larger
        // tap target and the sheet must not be scrolled to reach it.
        final clear = find.ancestor(
          of: find.text(tr('clear_module', locale)),
          matching: find.byType(KitButton),
        );
        expect(clear, findsOneWidget);
        // The sheet's contents lay out beyond the test viewport, so drive
        // the button through its callback rather than a tap; what matters
        // here is that it exists, is enabled, and is wired to this module.
        tester.widget<KitButton>(clear).onPressed!();
        await tester.pump(const Duration(seconds: 1));

        // It must say what clearing does before doing it.
        expect(find.text(tr('clear_module_title', locale)), findsOneWidget);
        expect(toyota.clearedModules, isEmpty);

        await tester.tap(find.widgetWithText(TextButton, tr('cancel', locale)));
        await tester.pump(const Duration(seconds: 1));
        expect(toyota.clearedModules, isEmpty);

        // Confirming sends it, for the module whose lamp was tapped.
        final scansBefore = toyota.scanModulesCalls;
        tester.widget<KitButton>(clear).onPressed!();
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(
          find.widgetWithText(TextButton, tr('clear_module', locale)),
        );
        await tester.pump(const Duration(seconds: 1));

        expect(toyota.clearedModules, [VehicleModule.abs]);
        // The module is re-read rather than assumed clean.
        expect(toyota.scanModulesCalls, greaterThan(scansBefore));
        await tester.pump(const Duration(seconds: 9));
        await unmount(tester);
      });

      testWidgets('[$lang] BMW: a fault in the crash sensor (ICM) lights the '
          'airbag lamp, and clearing the lamp clears both modules',
          (tester) async {
        final bmw = FakeOBDAdapter()
          ..vinToReturn = 'WBA6A0C50ED000001'
          ..clearModuleResult = const CommandResult(CommandStatus.done)
          ..moduleResults = const [
            // The ACSM itself is clean…
            ModuleScanResult(VehicleModule.airbag, ModuleScanStatus.read),
            // …the fault sits in the ICM's central crash sensor.
            ModuleScanResult(VehicleModule.crashSensor, ModuleScanStatus.read, [
              '931C20',
            ]),
          ];
        addTearDown(bmw.dispose);
        await mountConnected(tester, locale: locale, adapter: bmw);
        await tester.pump(const Duration(seconds: 1));

        expect(lit(tester, 'airbag', locale), isTrue);

        final tile = find.ancestor(
          of: find.descendant(
            of: find.byType(GridView),
            matching: find.text(tr('airbag', locale)),
          ),
          matching: find.byType(KitLampTile),
        );
        await tester.ensureVisible(tile);
        await tester.pump();
        await tester.tap(tile);
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('931C20'), findsWidgets);

        final clear = find.ancestor(
          of: find.text(tr('clear_module', locale)),
          matching: find.byType(KitButton),
        );
        tester.widget<KitButton>(clear).onPressed!();
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(
          find.widgetWithText(TextButton, tr('clear_module', locale)),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(bmw.clearedModules,
            [VehicleModule.airbag, VehicleModule.crashSensor]);
        await tester.pump(const Duration(seconds: 9));
        await unmount(tester);
      });

      testWidgets('[$lang] a BMW body code is explained instead of "no '
          'description", with the AI mechanic one tap away', (tester) async {
        final bmw = FakeOBDAdapter()
          ..vinToReturn = 'WBA6A0C50ED000001'
          ..moduleResults = const [
            ModuleScanResult(VehicleModule.body, ModuleScanStatus.read, [
              '930A12',
            ]),
          ];
        addTearDown(bmw.dispose);
        await mountConnected(tester, locale: locale, adapter: bmw);
        await tester.pump(const Duration(seconds: 1));

        final tile = find.ancestor(
          of: find.descendant(
            of: find.byType(GridView),
            matching: find.text(tr('body', locale)),
          ),
          matching: find.byType(KitLampTile),
        );
        await tester.ensureVisible(tile);
        await tester.pump();
        await tester.tap(tile);
        await tester.pump(const Duration(seconds: 1));

        expect(find.textContaining('930A12'), findsWidgets);
        // The description lookup reads the bundled dictionary: real I/O,
        // which also lets the fault alert start its sound player. Those
        // platform channels succeed with nothing here (as in the flow
        // tests).
        const codec = StandardMethodCodec();
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.allMessagesHandler = (channel, mockHandler, message) {
          if (mockHandler != null) return mockHandler(message);
          if (channel.startsWith('xyz.luan/audioplayers') ||
              channel == 'dexterous.com/flutter/local_notifications') {
            final call = codec.decodeMethodCall(message);
            return Future.value(
              codec.encodeSuccessEnvelope(
                call.method == 'initialize' ? true : null,
              ),
            );
          }
          return null;
        };
        addTearDown(() => messenger.allMessagesHandler = null);
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump();
        }
        expect(find.text(tr('dtc_maker_code', locale)), findsOneWidget);
        expect(find.text(tr('dtc_no_description', locale)), findsNothing);
        expect(find.text(tr('ask_ai_codes', locale)), findsOneWidget);
        await tester.pump(const Duration(seconds: 9));
        await unmount(tester);
      });

      testWidgets('[$lang] a maker without a profile is not scanned and keeps '
          'the "N/A" lamps', (tester) async {
        final changan = FakeOBDAdapter()
          ..vinToReturn = 'LS5A3DKE0NA000001'
          ..moduleResults = const [
            ModuleScanResult(VehicleModule.airbag, ModuleScanStatus.read),
          ];
        addTearDown(changan.dispose);
        await mountConnected(tester, locale: locale, adapter: changan);
        await tester.pump(const Duration(seconds: 1));
        expect(changan.scannedProfile, isNull);
        expect(
          find.byKey(const ValueKey('dash_lamp_na_airbag')),
          findsOneWidget,
        );
        await unmount(tester);
      });

      testWidgets('[$lang] tapping the airbag lamp opens its deep check, '
          'even when the lamp is OK', (tester) async {
        final toyota = FakeOBDAdapter()
          ..vinToReturn = 'JTDKN3DU0A0123456'
          ..moduleResults = const [
            ModuleScanResult(VehicleModule.airbag, ModuleScanStatus.read),
          ]
          ..reportToReturn = const ModuleReport(
            module: VehicleModule.airbag,
            address: ModuleAddress(0x780, 0x788),
          );
        addTearDown(toyota.dispose);
        await mountConnected(tester, locale: locale, adapter: toyota);
        await tester.pump(const Duration(seconds: 1));
        expect(lamp(tester, 'airbag', locale).state, LampState.ok);

        final tile = find.ancestor(
          of: find.descendant(
            of: find.byType(GridView),
            matching: find.text(tr('airbag', locale)),
          ),
          matching: find.byType(KitLampTile),
        );
        await tester.ensureVisible(tile);
        await tester.pump();
        await tester.tap(tile);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(seconds: 1));

        expect(
          find.text(
            tr('deep_title', locale).replaceAll('{module}', tr('airbag', locale)),
          ),
          findsOneWidget,
        );
        expect(toyota.inspected, [VehicleModule.airbag]);
        await tester.pump(const Duration(seconds: 1));
        await unmount(tester);
      });

      testWidgets('[$lang] on a BMW the airbag deep check also reads the '
          'central crash sensor (ICM)', (tester) async {
        final bmw = FakeOBDAdapter()
          ..vinToReturn = 'WBA6A0C50ED000001'
          ..moduleResults = const [
            ModuleScanResult(VehicleModule.airbag, ModuleScanStatus.read),
            ModuleScanResult(VehicleModule.crashSensor, ModuleScanStatus.read),
          ]
          ..reportToReturn = const ModuleReport(
            module: VehicleModule.airbag,
            address: ModuleAddress.bmw(0x01),
          );
        addTearDown(bmw.dispose);
        await mountConnected(tester, locale: locale, adapter: bmw);
        await tester.pump(const Duration(seconds: 1));

        final tile = find.ancestor(
          of: find.descendant(
            of: find.byType(GridView),
            matching: find.text(tr('airbag', locale)),
          ),
          matching: find.byType(KitLampTile),
        );
        await tester.ensureVisible(tile);
        await tester.pump();
        await tester.tap(tile);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(seconds: 1));

        expect(bmw.inspected, [
          VehicleModule.airbag,
          VehicleModule.crashSensor,
        ]);
        await tester.pump(const Duration(seconds: 1));
        await unmount(tester);
      });

      testWidgets('[$lang] a car that gives no VIN asks for its maker, and '
          'the modules are scanned with the one chosen', (tester) async {
        final gulf = FakeOBDAdapter()
          ..vinToReturn = null
          ..moduleResults = const [
            ModuleScanResult(VehicleModule.airbag, ModuleScanStatus.read),
          ];
        addTearDown(gulf.dispose);
        await mountConnected(tester, locale: locale, adapter: gulf);
        await tester.pump(const Duration(seconds: 1));

        // Not scanned blind, and not silently skipped either: it asks.
        expect(gulf.scannedProfile, isNull);
        final card = find.text(tr('maker_unknown', locale));
        expect(card, findsOneWidget);

        await tester.ensureVisible(card);
        await tester.tap(card);
        // Let the sheet finish sliding up before tapping inside it.
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text(tr('maker_pick_title', locale)), findsOneWidget);
        final kia = find.text('Hyundai / Kia / Genesis');
        await tester.ensureVisible(kia);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(kia);
        await tester.pump(const Duration(seconds: 1));

        expect(gulf.scannedProfile, VehicleProfile.hyundaiKia);
        expect(lamp(tester, 'airbag', locale).state, LampState.ok);
        expect(
          find.text(
            tr(
              'maker_chosen',
              locale,
            ).replaceAll('{maker}', 'Hyundai / Kia / Genesis'),
          ),
          findsOneWidget,
        );
        await unmount(tester);
      });

      testWidgets('[$lang] a readable VIN of a maker without addresses offers '
          'the module search; a known maker does not', (tester) async {
        Future<void> expectCard(String vin, Matcher matcher) async {
          final car = FakeOBDAdapter()..vinToReturn = vin;
          addTearDown(car.dispose);
          await mountConnected(tester, locale: locale, adapter: car);
          await tester.pump(const Duration(seconds: 1));
          expect(
            find.text(tr('modules_unknown', locale)),
            matcher,
            reason: vin,
          );
          expect(tester.takeException(), isNull);
          await unmount(tester);
        }

        await expectCard('LVVDB11B1NA000001', findsOneWidget); // Chery
        await expectCard('JTDKN3DU0A0123456', findsNothing); // Toyota
        await expectCard('KL8AA1AB1NA000001', findsNothing); // GM
      });

      testWidgets('[$lang] a car without standard OBD-II whose faults cannot '
          'be read is "unknown", never "excellent"', (tester) async {
        final ev = FakeOBDAdapter()
          ..sharesStandardObd = false
          ..dtcsUnreadable = true;
        addTearDown(ev.dispose);
        await mountConnected(tester, locale: locale, adapter: ev);
        await tester.pump(const Duration(seconds: 1));

        expect(find.text(tr('dash_modules_only', locale)), findsOneWidget);
        expect(find.text(tr('dash_health_unknown', locale)), findsOneWidget);
        expect(find.text(tr('dash_health_excellent', locale)), findsNothing);
        expect(find.text(tr('dash_no_issues', locale)), findsNothing);
        expect(tester.takeException(), isNull);
        await unmount(tester);
      });

      // ── 6d. Readings the car doesn't have ──

      testWidgets('[$lang] a reading the car does not provide shows "N/A", '
          'one that just has not arrived shows "--"', (tester) async {
        await mountConnected(tester, locale: locale);
        fake.emitLiveData(const OBDLiveData(
          rpm: 800,
          coolantTempC: 90,
          unsupported: {OBDReading.oilTemp, OBDReading.o2B2S1},
        ));
        await tester.pump();
        final na = find.byKey(const ValueKey('live_tile_na'));
        expect(na, findsNWidgets(2));
        for (final t in tester.widgetList<Text>(na)) {
          expect(t.data, tr('dash_lamp_na', locale));
        }
        // Fuel level: no value yet, but not ruled out.
        expect(find.text('--'), findsWidgets);
        await unmount(tester);
      });

      // ── 7. Chassis codes → lamps ──

      testWidgets('[$lang] manufacturer chassis code C1201 lights no steering '
          'lamp; SAE steering / ABS / traction codes light theirs', (
        tester,
      ) async {
        fake.dtcsToReturn = ['C1201'];
        await mountConnected(tester, locale: locale);
        expect(lit(tester, 'steering', locale), isFalse);
        expect(lit(tester, 'abs', locale), isFalse);
        expect(lit(tester, 'traction', locale), isFalse);
        // Still a fault code on the health card.
        expect(
          find.text(tr('dash_fault_code_n', locale).replaceAll('{n}', '1')),
          findsOneWidget,
        );
        await unmount(tester);

        await OBDService.instance.disconnect();
        fake.dtcsToReturn = ['C0035', 'C0110', 'C0450'];
        await mountConnected(tester, locale: locale);
        expect(lit(tester, 'abs', locale), isTrue); // C0035 wheel speed
        expect(lit(tester, 'traction', locale), isTrue); // C0110
        expect(lit(tester, 'steering', locale), isTrue); // C0450 assist actuator
        await unmount(tester);

        await OBDService.instance.disconnect();
        fake.dtcsToReturn = ['C0191', 'C2100'];
        await mountConnected(tester, locale: locale);
        expect(lit(tester, 'steering', locale), isTrue); // C0191 angle sensor
        expect(lit(tester, 'traction', locale), isFalse);
        await unmount(tester);

        // Per the bundled descriptions: C0196 is a yaw-rate sensor (ESC),
        // C0455 the brake-fluid level switch — neither is steering.
        await OBDService.instance.disconnect();
        fake.dtcsToReturn = ['C0196', 'C0455'];
        await mountConnected(tester, locale: locale);
        expect(lit(tester, 'steering', locale), isFalse);
        expect(lit(tester, 'traction', locale), isTrue); // C0196 yaw rate
        await unmount(tester);
      });

      // ── 8. Health card counts codes ──

      testWidgets('[$lang] health card counts confirmed codes, pending '
          'separately', (tester) async {
        // 3 confirmed + 1 pending lights 4 lamps (misfire, check engine,
        // network, fuel trim): the card must say 3 codes, +1 pending.
        fake.dtcsToReturn = ['P0300', 'P1336', 'U1012', '~P0171'];
        await mountConnected(tester, locale: locale);
        expect(
          find.text(tr('dash_fault_codes_n', locale).replaceAll('{n}', '3')),
          findsOneWidget,
        );
        expect(
          find.text(tr('dash_pending_codes_n', locale).replaceAll('{n}', '1')),
          findsOneWidget,
        );
        if (lang == 'en') {
          expect(find.text('3 active fault codes detected'), findsOneWidget);
        }
        await unmount(tester);
      });

      testWidgets('[$lang] only pending codes: no "0 active codes"', (
        tester,
      ) async {
        fake.dtcsToReturn = ['~P0171'];
        await mountConnected(tester, locale: locale);
        expect(
          find.text(tr('dash_pending_only_one', locale).replaceAll('{n}', '1')),
          findsOneWidget,
        );
        expect(
          find.text(tr('dash_fault_codes_n', locale).replaceAll('{n}', '0')),
          findsNothing,
        );
        await unmount(tester);
      });

      // ── 8b. Manual disconnect, check-engine lamp, units, partial rows ──

      testWidgets('[$lang] a manual disconnect clears the live readings '
          'instead of freezing them; a reconnect starts from "--"', (
        tester,
      ) async {
        Finder rpmGauge() => find.widgetWithText(OBDGauge, 'RPM');
        await mountConnected(tester, locale: locale);
        fake.emitLiveData(
          const OBDLiveData(rpm: 2500, speedKmh: 80, batteryVoltage: 14.1),
        );
        await tester.pump();
        await tester.pump();
        expect(
          find.descendant(of: rpmGauge(), matching: find.text('2500')),
          findsOneWidget,
        );
        expect(find.text('14.1'), findsOneWidget);

        await OBDService.instance.disconnect();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text(tr('obd_not_connected', locale)), findsOneWidget);
        expect(find.text('2500'), findsNothing);
        expect(find.text('80'), findsNothing);
        expect(find.text('14.1'), findsNothing);
        expect(
          find.descendant(of: rpmGauge(), matching: find.text('--')),
          findsOneWidget,
        );

        // Reconnecting doesn't bring the pre-disconnect readings back.
        await OBDService.instance.initialize(MockBluetoothDevice());
        await tester.pump();
        expect(find.text('2500'), findsNothing);
        await tester.pump(const Duration(seconds: 1));
        await unmount(tester);
      });

      testWidgets('[$lang] check engine is lit whenever the MIL is on or a '
          'confirmed P-code exists, and its sheet lists the codes', (
        tester,
      ) async {
        Finder lampTile(String key) => find.ancestor(
          of: find.descendant(
            of: find.byType(GridView),
            matching: find.text(tr(key, locale)),
          ),
          matching: find.byType(KitLampTile),
        );
        Finder inSheet(String text) => find.descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.text(text),
        );
        Future<void> openCheckEngine() async {
          await tester.ensureVisible(lampTile('check_engine'));
          await tester.tap(lampTile('check_engine'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
        }

        // P0420 belongs to the Exhaust lamp: the cluster's MIL is on for it,
        // so check engine must not read OK next to it.
        fake.dtcsToReturn = ['P0420'];
        await mountConnected(tester, locale: locale);
        expect(lit(tester, 'exhaust', locale), isTrue);
        expect(lit(tester, 'check_engine', locale), isTrue);
        await openCheckEngine();
        expect(inSheet('P0420'), findsOneWidget);
        await unmount(tester);

        // A residual code (no dedicated lamp) is what its sheet lists.
        await OBDService.instance.disconnect();
        fake.dtcsToReturn = ['P0016', 'P0420'];
        await mountConnected(tester, locale: locale);
        expect(lit(tester, 'check_engine', locale), isTrue);
        await openCheckEngine();
        expect(inSheet('P0016'), findsOneWidget);
        expect(inSheet('P0420'), findsNothing);
        await unmount(tester);

        // A pending code with its own lamp and the MIL off: that lamp
        // warns, check engine stays OK (the MIL isn't on for it yet).
        await OBDService.instance.disconnect();
        fake.dtcsToReturn = ['~P0420'];
        await mountConnected(tester, locale: locale);
        expect(lit(tester, 'exhaust', locale), isTrue);
        expect(lamp(tester, 'check_engine', locale).state, LampState.ok);
        await unmount(tester);

        // MIL on (readiness) with only a network code: still lit, and the
        // sheet explains it with the confirmed code.
        await OBDService.instance.disconnect();
        final milOn = _MilOnFakeAdapter()..dtcsToReturn = ['U0100'];
        addTearDown(milOn.dispose);
        await mountConnected(tester, locale: locale, adapter: milOn);
        expect(lit(tester, 'mil', locale), isTrue);
        expect(lit(tester, 'check_engine', locale), isTrue);
        await openCheckEngine();
        expect(inSheet('U0100'), findsOneWidget);
        await unmount(tester);
      });

      testWidgets('[$lang] check engine and MAF stay OK without a code '
          'or the MIL, whatever the live values', (tester) async {
        await mountConnected(tester, locale: locale);
        // Hot intake air, high revs and knock retard: none is a stored
        // fault, and none may latch the lamp.
        fake.emitLiveData(const OBDLiveData(
          rpm: 6800,
          intakeAirTempC: 72,
          timingAdvanceDeg: -14,
          mapKpa: 230, // turbo boost
        ));
        await tester.pump();
        await tester.pump();
        expect(lamp(tester, 'check_engine', locale).state, LampState.ok);
        expect(lamp(tester, 'maf_sensor', locale).state, LampState.ok);
        fake.emitLiveData(const OBDLiveData(
          rpm: 800,
          intakeAirTempC: 35,
          timingAdvanceDeg: 8,
          mapKpa: 35,
        ));
        await tester.pump();
        await tester.pump();
        expect(lamp(tester, 'check_engine', locale).state, LampState.ok);
        expect(lamp(tester, 'maf_sensor', locale).state, LampState.ok);
        await tester.pump(const Duration(seconds: 1));
        await unmount(tester);
      });

      testWidgets('[$lang] units: speed / distance are localized, symbol '
          'units stay LTR with the same gap as every other tile', (
        tester,
      ) async {
        await mountConnected(tester, locale: locale);
        fake.emitLiveData(
          const OBDLiveData(
            rpm: 2150,
            speedKmh: 64,
            coolantTempC: 91,
            intakeAirTempC: 32,
            batteryVoltage: 13.9,
            mapKpa: 42,
            oilTempC: 95,
            o2B1S1Voltage: 0.62,
          ),
        );
        await tester.pump();
        await tester.pump();

        final speedGauge = find.widgetWithText(
          OBDGauge,
          tr('dash_speed', locale),
        );
        expect(
          find.descendant(
            of: speedGauge,
            matching: find.text(tr('unit_kmh', locale)),
          ),
          findsOneWidget,
        );
        if (lang == 'ar') {
          expect(tr('unit_kmh', locale), 'كم/س');
          expect(find.text('km/h'), findsNothing);
          // Trip card distance unit too.
          expect(find.textContaining('km/h'), findsNothing);
        }
        // Never pre-joined ("13.9V", "32°C", "42 kPa"): the number and the
        // symbol are separate LTR texts.
        for (final joined in ['13.9V', '32°C', '95°C', '42 kPa', '0.62V']) {
          expect(find.text(joined), findsNothing, reason: joined);
        }
        for (final value in ['13.9', '32', '91', '42', '95', '0.62']) {
          expect(find.text(value), findsOneWidget, reason: value);
        }
        for (final unit in ['V', '°C', 'kPa']) {
          final texts = tester.widgetList<Text>(find.text(unit));
          expect(texts, isNotEmpty, reason: unit);
          for (final t in texts) {
            expect(t.textDirection, TextDirection.ltr, reason: unit);
          }
        }
        // Same gap between value and unit in each tile.
        double gap(String value, String unit) {
          final v = tester.getRect(find.text(value));
          final u = tester.getRect(
            find.descendant(
              of: find
                  .ancestor(of: find.text(value), matching: find.byType(Row))
                  .first,
              matching: find.text(unit),
            ),
          );
          return u.left - v.right;
        }

        final gaps = [
          gap('13.9', 'V'),
          gap('32', '°C'),
          gap('91', '°C'),
          gap('42', 'kPa'),
        ];
        expect(gaps.first, greaterThan(0));
        for (final g in gaps) {
          expect(g, moreOrLessEquals(gaps.first, epsilon: 0.01));
        }
        await unmount(tester);
      });

      testWidgets('[$lang] partial live-data rows fill the width (no empty '
          'slot), connected and disconnected', (tester) async {
        Finder liveTile(String key) => find
            .ancestor(
              of: find.text(tr(key, locale)),
              matching: find.byType(KitCard),
            )
            .first;
        void expectFullRows() {
          final coolant = tester.getRect(liveTile('dash_coolant'));
          final battery = tester.getRect(liveTile('battery'));
          final rowLeft = coolant.left < battery.left
              ? coolant.left
              : battery.left;
          final rowRight = coolant.right > battery.right
              ? coolant.right
              : battery.right;
          // MAP + Timing (no rail pressure reported) share the full row.
          final map = tester.getRect(liveTile('dash_map'));
          final timing = tester.getRect(liveTile('timing'));
          final left = map.left < timing.left ? map.left : timing.left;
          final right = map.right > timing.right ? map.right : timing.right;
          expect(left, moreOrLessEquals(rowLeft, epsilon: 0.5));
          expect(right, moreOrLessEquals(rowRight, epsilon: 0.5));
          expect(map.width, greaterThan(coolant.width * 1.3));
        }

        await mountConnected(tester, locale: locale);
        fake.emitLiveData(
          const OBDLiveData(
            rpm: 900,
            mapKpa: 40,
            timingAdvanceDeg: 10,
            fuelTrimShortB2: 2,
            fuelTrimLongB2: -1,
          ),
        );
        await tester.pump();
        await tester.pump();
        expectFullRows();
        // Bank-2 trims (two tiles) fill their row too.
        final b2s = tester.getRect(
          find
              .ancestor(
                of: find.text('STFT B2'),
                matching: find.byType(KitCard),
              )
              .first,
        );
        final b2l = tester.getRect(
          find
              .ancestor(
                of: find.text('LTFT B2'),
                matching: find.byType(KitCard),
              )
              .first,
        );
        final coolant = tester.getRect(liveTile('dash_coolant'));
        expect(b2s.width, greaterThan(coolant.width * 1.3));
        expect(b2l.width, moreOrLessEquals(b2s.width, epsilon: 0.5));
        // With rail pressure reported the row has three equal tiles.
        fake.emitLiveData(
          const OBDLiveData(
            mapKpa: 40,
            timingAdvanceDeg: 10,
            fuelRailPressureKpa: 12000,
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(
          tester.getRect(liveTile('dash_map')).width,
          moreOrLessEquals(coolant.width, epsilon: 0.5),
        );
        await unmount(tester);

        await OBDService.instance.disconnect();
        await pumpScreen(tester, const DashboardScreen(), locale: locale);
        expectFullRows();
        await unmount(tester);
      });

      // ── 9. Layout at 390 px ──

      testWidgets('[$lang] connected dashboard (trip card running) lays out '
          'without overflow at 390 px', (tester) async {
        await mountConnected(tester, locale: locale);
        fake.emitLiveData(const OBDLiveData(rpm: 2500, speedKmh: 80));
        await tester.pump();
        await tester.pump();
        expect(TripService.instance.isRunning, isTrue);
        expect(find.text(tr('dash_trip_computer', locale)), findsOneWidget);
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -1500),
        );
        await tester.pump();
        expectNoException(tester);
        await unmount(tester);
      });

      testWidgets('[$lang] small phone (360x640): connected (codes, live '
          'data, trip card) and disconnected dashboards lay out without '
          'overflow', (tester) async {
        Future<void> scrollThrough() async {
          for (var i = 0; i < 6; i++) {
            await tester.drag(
              find.byType(SingleChildScrollView).first,
              const Offset(0, -500),
            );
            await tester.pump();
            expectNoException(tester);
          }
        }

        fake.dtcsToReturn = ['P0300', 'C0035', 'U1012', '~P0171'];
        OBDService.setTestAdapter(fake);
        await OBDService.instance.initialize(MockBluetoothDevice());
        await pumpScreen(
          tester,
          const DashboardScreen(),
          locale: locale,
          size: smallPhone,
        );
        await tester.pump(const Duration(seconds: 1));
        fake.emitLiveData(const OBDLiveData(
          rpm: 7000,
          speedKmh: 128,
          coolantTempC: 108,
          intakeAirTempC: 30,
          batteryVoltage: 11.2,
          throttlePct: 18,
          fuelLevelPct: 55,
          engineLoad: 35,
          mapKpa: 40,
          timingAdvanceDeg: -7.5,
          fuelTrimShortPct: 22.5,
          fuelTrimLongPct: -12,
          fuelTrimShortB2: 3,
          fuelTrimLongB2: -4,
          oilTempC: 95,
          fuelRailPressureKpa: 12000,
          o2B1S1Voltage: 0.45,
        ));
        await tester.pump();
        await tester.pump();
        expect(TripService.instance.isRunning, isTrue);
        expectNoException(tester);
        await scrollThrough();
        await unmount(tester);

        await OBDService.instance.disconnect();
        await pumpScreen(
          tester,
          const DashboardScreen(),
          locale: locale,
          size: smallPhone,
        );
        expect(find.text(tr('obd_not_connected', locale)), findsOneWidget);
        expectNoException(tester);
        await scrollThrough();
        await unmount(tester);
      });
    }
  });
}
