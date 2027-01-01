import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/constants/app_routes.dart';
import 'package:mycar/core/services/dtc_advice.dart';
import 'package:mycar/core/services/dtc_part_guide.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/core/ui_kit/ui_kit.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/code_detail_screen.dart';
import 'package:mycar/modules/home/presentation/pages/moduleDetailScreen/module_detail_screen.dart';

import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart';

const _bmwVin = 'WBA6B2C50ED129000';
const _tall = Size(390, 4200);

/// An ABS module holding a BMW-numbered fault (lamp on, failing now), a
/// stored SAE one, and a BMW-numbered one that begins like an SAE code.
const _abs = ModuleReport(
  module: VehicleModule.abs,
  address: ModuleAddress(0x6F1, 0x629),
  faults: [
    DtcRecord('5E20A1', 0x89, '5E20A1'),
    DtcRecord('C0040', 0x08, '404000'),
    DtcRecord('C0FFEE', 0x08, 'C0FFEE'),
  ],
);

Map<String, dynamic> _fault(String code, {String? module}) => {
  'code': code,
  'title': 'Title of $code',
  'title_ar': 'عنوان $code',
  'severity': 'warning',
  'system': 'ABS',
  'system_ar': 'ABS',
  'description': 'Title of $code',
  'description_ar': 'عنوان $code',
  'pending': false,
  'module': ?module,
};

void main() {
  late FakeOBDAdapter fake;

  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake);
  });
  tearDown(() => fake.dispose());

  Future<RecordingObserver> openDeepCheck(
    WidgetTester tester, {
    Locale locale = en,
  }) async {
    final observer = RecordingObserver();
    fake.reportToReturn = _abs;
    await OBDService.instance.initialize(MockBluetoothDevice());
    await pumpScreen(
      tester,
      const ModuleDetailScreen(
        module: VehicleModule.abs,
        title: 'ABS',
        vin: _bmwVin,
      ),
      locale: locale,
      size: const Size(390, 1600),
      observer: observer,
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    }
    await tester.pump();
    return observer;
  }

  Map<String, dynamic> args(RecordingObserver o) =>
      o.pushed.last.settings.arguments as Map<String, dynamic>;

  group('deep check', () {
    for (final locale in [en, ar]) {
      testWidgets('[${locale.languageCode}] every fault offers the '
          'illustrated explanation', (tester) async {
        await openDeepCheck(tester, locale: locale);
        expect(find.text(tr('dtc_guide_open', locale)), findsNWidgets(3));
        expectNoException(tester);
      });
    }

    testWidgets('a maker-numbered fault opens the details with its module', (
      tester,
    ) async {
      final observer = await openDeepCheck(tester);
      await tester.tap(find.byKey(const Key('deep_fault_abs_5E20A1')));
      await tester.pumpAndSettle();

      expect(observer.pushedNames.last, AppRoutes.codeDetail);
      final a = args(observer);
      expect(a['code'], '5E20A1');
      expect(a['module'], 'abs');
      expect(a['system'], 'ABS');
      expect(a['pending'], isFalse);
      // Failing now with the lamp on, meaning unknown: a warning, no more.
      expect(a['severity'], 'warning');
      expect(a['title'], contains('BMW'));
      expect(a['title'], isNot(contains('{make}')));
    });

    testWidgets('an SAE fault opens under its five-character code', (
      tester,
    ) async {
      final observer = await openDeepCheck(tester);
      await tester.tap(find.byKey(const Key('deep_fault_abs_C0040')));
      await tester.pumpAndSettle();

      final a = args(observer);
      expect(a['code'], 'C0040');
      expect(a['module'], 'abs');
      expect(a['title'], isA<String>());
    });
  });

  testWidgets('a maker number that begins like an SAE code is shown whole', (
    tester,
  ) async {
    final observer = await openDeepCheck(tester);
    await tester.tap(find.byKey(const Key('deep_fault_abs_C0FFEE')));
    await tester.pumpAndSettle();
    expect(args(observer)['code'], 'C0FFEE');
    expect(args(observer)['module'], 'abs');
  });

  group('details of a module fault', () {
    testWidgets('a maker-numbered code is explained by its module', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        CodeDetailScreen(code: _fault('5E20A1', module: 'abs')),
        size: _tall,
      );
      final guide = DtcPartGuide.ofModule(VehicleModule.abs);

      expect(find.byKey(const Key('dtc_guide_section')), findsOneWidget);
      expect(find.text(guide.name.en), findsOneWidget);
      expect(find.text(guide.fault.en), findsOneWidget);
      // It is the system, not the exact part, and the screen says so.
      expect(find.text(tr('dtc_guide_general')), findsOneWidget);
      expect(find.byKey(const Key('dtc_figure_abs_unit')), findsOneWidget);
      expect(
        find.byKey(const Key('dtc_figure_wheel_speed_sensor')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('dtc_zone_brakes')), findsOneWidget);
      expect(find.byType(SvgPicture), findsNWidgets(3));
      // Nothing is known about the code itself: no dead-end solution button.
      expect(find.widgetWithText(KitButton, tr('view_solution')), findsNothing);
      expectNoException(tester);
    });

    testWidgets('[ar] the module explanation is in Arabic', (tester) async {
      await pumpScreen(
        tester,
        CodeDetailScreen(code: _fault('930A12', module: 'airbag')),
        locale: ar,
        size: _tall,
      );
      final guide = DtcPartGuide.ofModule(VehicleModule.airbag);
      expect(find.text(guide.name.ar), findsOneWidget);
      expect(find.text(tr('dtc_guide_general', ar)), findsOneWidget);
      expectNoException(tester);
    });

    testWidgets('the same code without a module gets no explanation', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        CodeDetailScreen(code: _fault('5E20A1')),
        size: _tall,
      );
      expect(find.byKey(const Key('dtc_guide_section')), findsNothing);
      expectNoException(tester);
    });

    testWidgets('an SAE code with a group keeps its own explanation and '
        'its solution', (tester) async {
      await pumpScreen(
        tester,
        CodeDetailScreen(code: _fault('C0040', module: 'abs')),
        size: _tall,
      );
      expect(
        find.text(DtcPartGuide.of(DtcPart.wheelSpeed).name.en),
        findsOneWidget,
      );
      expect(find.text(tr('dtc_guide_general')), findsNothing);
      expect(
        find.widgetWithText(KitButton, tr('view_solution')),
        findsOneWidget,
      );
      expectNoException(tester);
    });

    for (final locale in [en, ar]) {
      testWidgets('[${locale.languageCode}] every module fits a small phone', (
        tester,
      ) async {
        for (final m in VehicleModule.values) {
          await pumpScreen(
            tester,
            CodeDetailScreen(code: _fault('930A12', module: m.name)),
            locale: locale,
            size: const Size(320, 640),
          );
          expect(
            find.text(DtcPartGuide.ofModule(m).name.of(locale.languageCode)),
            findsOneWidget,
            reason: m.name,
          );
          expectNoException(tester);
        }
      });
    }
  });
}
