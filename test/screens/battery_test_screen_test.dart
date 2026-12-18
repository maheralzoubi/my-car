import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/constants/app_routes.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/core/ui_kit/ui_kit.dart';
import 'package:mycar/modules/home/presentation/pages/batteryTestScreen/battery_test_screen.dart';
import 'package:mycar/modules/home/presentation/pages/maintenanceScreen/maintenance_screen.dart';

import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart';

void main() {
  late FakeOBDAdapter fake;

  setUpAll(loadAppFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake);
  });

  tearDown(() => fake.dispose());

  /// Feeds [volts] to the next measurement, taps [button] and lets the
  /// sampling run out.
  Future<void> measure(
    WidgetTester tester,
    String button,
    List<double> volts, {
    bool last = false,
  }) async {
    fake
      ..voltagesToReturn = volts
      ..voltageReads = 0;
    // Steps 1 and 3 share a label: [last] picks step 3's button.
    final target = last ? find.text(button).last : find.text(button).first;
    await tester.scrollUntilVisible(target, 200);
    await tester.tap(target);
    await tester.pump();
    // Longest step: 80 readings, 100 ms apart, plus the polling pause.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  }

  const crankHealthy = [12.5, 12.5, 10.4, 10.1, 10.6, 13.9, 14.1];

  testWidgets('not connected: says so and offers the connection screen',
      (tester) async {
    await pumpScreen(tester, const BatteryTestScreen());
    expectNoException(tester);
    expect(find.text(tr('no_obd_connected')), findsOneWidget);
    expect(find.text(tr('go_to_connection')), findsOneWidget);
    expect(find.text(tr('batt_step1_title')), findsNothing);
  });

  group('connected', () {
    setUp(() async {
      await OBDService.instance.initialize(MockBluetoothDevice());
    });

    testWidgets('steps unlock in order', (tester) async {
      await pumpScreen(tester, const BatteryTestScreen());
      final buttons = tester.widgetList<KitButton>(find.byType(KitButton));
      expect(buttons.map((b) => b.onPressed != null), [true, false, false]);
    });

    testWidgets('a healthy car: three good readings and an OK verdict',
        (tester) async {
      await pumpScreen(tester, const BatteryTestScreen());

      await measure(tester, tr('batt_measure'), [12.6]);
      expect(find.text('12.6 V'), findsOneWidget);
      expect(find.text(tr('batt_grade_good')), findsOneWidget);

      await measure(tester, tr('batt_start_measure'), crankHealthy);
      expect(
        find.text(tr('batt_lowest').replaceAll('{v}', '10.1 V')),
        findsOneWidget,
      );

      await measure(tester, tr('batt_measure'), [14.1], last: true);
      expect(find.text('14.1 V'), findsOneWidget);
      expect(find.text(tr('batt_charge_ok')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('battery_verdict')),
        200,
      );
      expect(find.text(tr('batt_sum_ok')), findsOneWidget);
      await tester.scrollUntilVisible(find.text(tr('batt_restart')), 200);
      await tester.tap(find.text(tr('batt_restart')));
      await tester.pumpAndSettle();
      // Back to the start: only step 1 can be measured.
      await tester.scrollUntilVisible(find.text(tr('batt_step1_title')), -200);
      expect(find.byKey(const Key('battery_verdict')), findsNothing);
    });

    testWidgets('a dead alternator is called out', (tester) async {
      await pumpScreen(tester, const BatteryTestScreen());
      await measure(tester, tr('batt_measure'), [12.3]);
      await measure(tester, tr('batt_start_measure'), crankHealthy);
      await measure(tester, tr('batt_measure'), [12.2], last: true);
      expect(find.text(tr('batt_charge_none')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('battery_verdict')),
        200,
      );
      expect(find.text(tr('batt_sum_alternator')), findsOneWidget);
    });

    testWidgets('no start during the window asks to try again',
        (tester) async {
      await pumpScreen(tester, const BatteryTestScreen());
      await measure(tester, tr('batt_measure'), [12.6]);
      await measure(tester, tr('batt_start_measure'), [12.6, 12.5, 12.6]);
      expect(find.text(tr('batt_no_crank')), findsOneWidget);
    });

    testWidgets('an adapter without a voltage reading says so',
        (tester) async {
      await pumpScreen(tester, const BatteryTestScreen());
      await measure(tester, tr('batt_measure'), []);
      expect(find.text(tr('batt_no_reading')), findsOneWidget);
    });

    testWidgets('low charging on a smart-charging car explains itself',
        (tester) async {
      await pumpScreen(tester, const BatteryTestScreen());
      await measure(tester, tr('batt_measure'), [12.7]);
      await measure(tester, tr('batt_start_measure'), crankHealthy);
      await measure(tester, tr('batt_measure'), [13.0], last: true);
      expect(find.text(tr('batt_charge_low_sub')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('battery_verdict')),
        200,
      );
      expect(find.text(tr('batt_sum_watch')), findsOneWidget);
    });

    for (final locale in [en, ar]) {
      testWidgets('[${locale.languageCode}] whole test fits a small phone',
          (tester) async {
        await pumpScreen(
          tester,
          const BatteryTestScreen(),
          locale: locale,
          size: smallPhone,
        );
        await measure(tester, tr('batt_measure', locale), [12.6]);
        await measure(tester, tr('batt_start_measure', locale), crankHealthy);
        await measure(tester, tr('batt_measure', locale), [14.1], last: true);
        expectNoException(tester);
        if (locale == ar) {
          expect(englishLeaks(tester, allow: {'OBD', 'BMW'}), isEmpty);
        }
      });
    }
  });

  group('maintenance screen entry', () {
    testWidgets('connected: the button opens the battery test',
        (tester) async {
      await OBDService.instance.initialize(MockBluetoothDevice());
      final observer = RecordingObserver();
      await pumpScreen(
        tester,
        const MaintenanceScreen(),
        observer: observer,
        routes: {AppRoutes.batteryTest: (_) => const BatteryTestScreen()},
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr('batt_open')));
      await tester.pumpAndSettle();
      expect(observer.pushedNames.last, AppRoutes.batteryTest);
      expect(find.text(tr('batt_step1_title')), findsOneWidget);
    });

    testWidgets('not connected: no button', (tester) async {
      await pumpScreen(tester, const MaintenanceScreen());
      await tester.pumpAndSettle();
      expect(find.text(tr('batt_open')), findsNothing);
    });
  });
}
