import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/services/engine_checks.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/modules/home/presentation/pages/engineHealthScreen/engine_health_screen.dart';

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

  testWidgets('not connected', (tester) async {
    await pumpScreen(tester, const EngineHealthScreen());
    expect(find.text(tr('no_obd_connected')), findsOneWidget);
  });

  group('connected', () {
    setUp(() async => OBDService.instance.initialize(MockBluetoothDevice()));

    Future<void> readMisfires(WidgetTester tester) async {
      await tester.tap(find.text(tr('eh_read')));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    }

    testWidgets('misfires: the worst cylinder is named', (tester) async {
      fake.misfiresToReturn = const {
        1: MisfireCount(recent: 0, average: 0),
        2: MisfireCount(recent: 0, average: 0),
        3: MisfireCount(recent: 18, average: 6),
      };
      await pumpScreen(tester, const EngineHealthScreen());
      await readMisfires(tester);
      expect(find.text(tr('eh_cylinder').replaceAll('{n}', '3')),
          findsOneWidget);
      expect(
        find.text(tr('eh_misfire_worst').replaceAll('{n}', '3')),
        findsOneWidget,
      );
      expect(find.text(tr('eh_read_again')), findsOneWidget);
    });

    testWidgets('misfires: all zero', (tester) async {
      fake.misfiresToReturn = const {1: MisfireCount(recent: 0, average: 0)};
      await pumpScreen(tester, const EngineHealthScreen());
      await readMisfires(tester);
      expect(find.text(tr('eh_misfire_none')), findsOneWidget);
    });

    testWidgets('misfires: a car without mode 06 says so', (tester) async {
      await pumpScreen(tester, const EngineHealthScreen());
      await readMisfires(tester);
      expect(find.text(tr('eh_misfire_unsupported')), findsOneWidget);
    });

    /// Starts trim step [index] (0 idle, 1 raised) and feeds [samples]
    /// (rpm, short trim, long trim) during its window.
    Future<void> trimStep(
      WidgetTester tester,
      int index,
      List<(double, double, double)> samples,
    ) async {
      final button = find.text(tr('eh_trim_start')).at(index);
      await tester.scrollUntilVisible(button, 200);
      await tester.tap(button);
      await tester.pump();
      for (final (rpm, st, lt) in samples) {
        fake.emitLiveData(OBDLiveData(
          rpm: rpm,
          fuelTrimShortPct: st,
          fuelTrimLongPct: lt,
        ));
        await tester.pump(const Duration(milliseconds: 500));
      }
      await tester.pump(EngineHealthScreen.trimWindow);
      await tester.pumpAndSettle();
    }

    testWidgets('fuel trims: lean at idle, fine at 2500 → vacuum leak',
        (tester) async {
      await pumpScreen(tester, const EngineHealthScreen());
      await trimStep(tester, 0, [
        (780, 8, 10), (790, 9, 10), (800, 7, 10), (785, 8, 10),
      ]);
      // Lean at idle alone: asks for step 2.
      expect(find.text(tr('eh_trim_lean_idle_only')), findsOneWidget);
      await trimStep(tester, 1, [
        (2500, 1, 2), (2480, 0, 2), (2520, 2, 2), (2510, 1, 2),
      ]);
      expect(find.text(tr('eh_trim_vacuumLeak')), findsOneWidget);
    });

    testWidgets('fuel trims: normal', (tester) async {
      await pumpScreen(tester, const EngineHealthScreen());
      await trimStep(tester, 0, [
        (780, 1, 2), (790, -1, 2), (800, 0, 2), (785, 1, 2),
      ]);
      expect(find.text(tr('eh_trim_normal')), findsOneWidget);
    });

    testWidgets('fuel trims: not at idle → too few readings', (tester) async {
      await pumpScreen(tester, const EngineHealthScreen());
      await trimStep(tester, 0, [(2500, 1, 2), (2600, 1, 2)]);
      expect(find.text(tr('eh_trim_few_idle')), findsOneWidget);
      expect(find.byKey(const Key('trim_verdict')), findsNothing);
    });

    testWidgets('step 2 waits for step 1', (tester) async {
      await pumpScreen(tester, const EngineHealthScreen());
      final buttons = find.ancestor(
        of: find.text(tr('eh_trim_start')),
        matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'KitButton'),
      );
      expect(buttons, findsNWidgets(2));
      final second = tester.widget(buttons.at(1)) as dynamic;
      expect(second.onPressed, isNull);
    });

    for (final locale in [en, ar]) {
      testWidgets('[${locale.languageCode}] fits a small phone',
          (tester) async {
        fake.misfiresToReturn = const {
          1: MisfireCount(recent: 2, average: 1),
          2: MisfireCount(recent: 0, average: 0),
        };
        await pumpScreen(
          tester,
          const EngineHealthScreen(),
          locale: locale,
          size: smallPhone,
        );
        await tester.tap(find.text(tr('eh_read', locale)));
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expectNoException(tester);
        if (locale == ar) {
          expect(englishLeaks(tester, allow: {'OBD', 'Mode'}), isEmpty);
        }
      });
    }
  });
}
