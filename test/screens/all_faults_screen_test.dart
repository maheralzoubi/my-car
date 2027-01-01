import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/constants/app_routes.dart';
import 'package:mycar/core/services/dtc_advice.dart';
import 'package:mycar/core/services/dtc_part_guide.dart';
import 'package:mycar/core/services/maintenance_service.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/core/ui_kit/ui_kit.dart';
import 'package:mycar/modules/home/presentation/pages/dashboardScreen/all_faults_screen.dart';
import 'package:mycar/modules/home/presentation/pages/dashboardScreen/dashboard_screen.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/code_detail_screen.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/dtc_guide_section.dart';

import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart';

const _bmwVin = 'WBA6A0C50ED000001';

/// Two engine codes (one pending) and three module codes in BMW's own
/// numbering: five faults.
const _screen = AllFaultsScreen(
  engineCodes: ['P0302', '~P0171'],
  moduleCodes: {
    VehicleModule.abs: ['5E20A1'],
    VehicleModule.airbag: ['~930A12', '930A13'],
  },
  vin: _bmwVin,
);

/// Lets the descriptions load (bundled dictionary: real I/O).
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump();
  }
}

Map<String, dynamic> _args(RecordingObserver o) =>
    o.pushed.last.settings.arguments as Map<String, dynamic>;

void main() {
  late FakeOBDAdapter fake;

  setUpAll(loadAppFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await MaintenanceService.instance.setMileage(0);
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake);
  });
  tearDown(() => fake.dispose());

  group('all faults', () {
    for (final locale in [en, ar]) {
      testWidgets('[${locale.languageCode}] lists every fault under its '
          'source', (tester) async {
        await pumpScreen(
          tester,
          _screen,
          locale: locale,
          size: const Size(390, 1800),
        );
        await _settle(tester);

        expect(
          find.text(tr('faults_all_sub_n', locale).replaceAll('{n}', '5')),
          findsOneWidget,
        );
        expect(find.text(tr('faults_all_engine', locale)), findsOneWidget);
        expect(find.text(tr('abs', locale)), findsOneWidget);
        expect(find.text(tr('airbag', locale)), findsOneWidget);
        for (final code in ['P0302', 'P0171', '5E20A1', '930A12', '930A13']) {
          expect(find.text(code), findsOneWidget, reason: code);
        }
        // Pending ones are marked: one engine code, one airbag code.
        expect(find.text(tr('dtc_pending', locale)), findsNWidgets(2));
        expect(find.text(tr('dtc_guide_open', locale)), findsNWidgets(5));
        // A maker's number says whose it is and which system holds it.
        final abs = DtcPartGuide.ofModule(VehicleModule.abs);
        expect(
          find.textContaining(abs.name.of(locale.languageCode)),
          findsOneWidget,
        );
        expect(find.textContaining('{make}'), findsNothing);
        expectNoException(tester);
      });

      testWidgets('[${locale.languageCode}] fits a small phone', (
        tester,
      ) async {
        await pumpScreen(tester, _screen, locale: locale, size: smallPhone);
        await _settle(tester);
        expectNoException(tester);
      });
    }

    testWidgets('an engine fault opens its details', (tester) async {
      final observer = RecordingObserver();
      await pumpScreen(
        tester,
        _screen,
        size: const Size(390, 1800),
        observer: observer,
      );
      await _settle(tester);

      await tester.tap(find.byKey(const Key('fault_engine_P0171')));
      await tester.pumpAndSettle();
      expect(observer.pushedNames.last, AppRoutes.codeDetail);
      final a = _args(observer);
      expect(a['code'], 'P0171');
      expect(a['pending'], isTrue);
      expect(a.containsKey('module'), isFalse);
      expect(a['title'], isA<String>());
    });

    testWidgets('a module fault opens its details with its module', (
      tester,
    ) async {
      final observer = RecordingObserver();
      await pumpScreen(
        tester,
        _screen,
        size: const Size(390, 1800),
        observer: observer,
      );
      await _settle(tester);

      await tester.tap(find.byKey(const Key('fault_abs_5E20A1')));
      await tester.pumpAndSettle();
      final a = _args(observer);
      expect(a['code'], '5E20A1');
      expect(a['module'], 'abs');
      expect(a['system'], tr('abs'));
      expect(a['pending'], isFalse);
      expect(a['severity'], 'warning');
    });

    testWidgets('the same code from two sources is listed under each', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        const AllFaultsScreen(
          engineCodes: ['U0100', '~U0100'],
          moduleCodes: {
            VehicleModule.abs: ['U0100'],
          },
        ),
      );
      await _settle(tester);
      // Twice in the engine list is one fault; the ABS's copy is its own.
      expect(find.text('U0100'), findsNWidgets(2));
      expect(
        find.text(tr('faults_all_sub_n').replaceAll('{n}', '2')),
        findsOneWidget,
      );
    });

    testWidgets('nothing read: says so', (tester) async {
      await pumpScreen(
        tester,
        const AllFaultsScreen(engineCodes: [], moduleCodes: {}),
      );
      expect(find.text(tr('faults_all_none')), findsOneWidget);
    });
  });

  group('dashboard', () {
    testWidgets('the fault line opens the list of every fault', (tester) async {
      final bmw = FakeOBDAdapter()
        ..vinToReturn = _bmwVin
        ..dtcsToReturn = ['P0302', '~P0171']
        ..moduleResults = const [
          ModuleScanResult(VehicleModule.abs, ModuleScanStatus.read, [
            '5E20A1',
          ]),
          ModuleScanResult(VehicleModule.airbag, ModuleScanStatus.read),
        ];
      addTearDown(bmw.dispose);
      // Loading descriptions is real I/O, which also lets the fault alert
      // start its sound player: those platform channels succeed with
      // nothing here (as in the dashboard tests).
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
      OBDService.setTestAdapter(bmw);
      await OBDService.instance.initialize(MockBluetoothDevice());
      final observer = RecordingObserver();
      await pumpScreen(tester, const DashboardScreen(), observer: observer);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));

      // One engine code and one ABS code are confirmed.
      expect(
        find.text(tr('dash_fault_codes_n').replaceAll('{n}', '2')),
        findsOneWidget,
      );
      await tapVisible(tester, find.byKey(const Key('dash_fault_line')));
      await tester.pump(const Duration(milliseconds: 600));
      await _settle(tester);

      expect(observer.pushedNames.last, '/all-faults');
      expect(find.byType(AllFaultsScreen), findsOneWidget);
      expect(find.byKey(const Key('fault_engine_P0302')), findsOneWidget);
      expect(find.byKey(const Key('fault_engine_P0171')), findsOneWidget);
      expect(find.byKey(const Key('fault_abs_5E20A1')), findsOneWidget);
      expectNoException(tester);

      await tester.pump(const Duration(seconds: 9));
      await OBDService.instance.disconnect();
      await unmount(tester);
    });
  });

  testWidgets('dashboard: a lamp\'s code opens its illustrated explanation', (
    tester,
  ) async {
    final bmw = FakeOBDAdapter()
      ..vinToReturn = _bmwVin
      ..moduleResults = const [
        ModuleScanResult(VehicleModule.airbag, ModuleScanStatus.read, [
          '930A12',
        ]),
      ];
    addTearDown(bmw.dispose);
    const codec = StandardMethodCodec();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.allMessagesHandler = (channel, mockHandler, message) {
      if (mockHandler != null) return mockHandler(message);
      if (channel.startsWith('xyz.luan/audioplayers') ||
          channel == 'dexterous.com/flutter/local_notifications') {
        final call = codec.decodeMethodCall(message);
        return Future.value(
          codec.encodeSuccessEnvelope(call.method == 'initialize' ? true : null),
        );
      }
      return null;
    };
    addTearDown(() => messenger.allMessagesHandler = null);
    OBDService.setTestAdapter(bmw);
    await OBDService.instance.initialize(MockBluetoothDevice());
    final observer = RecordingObserver();
    await pumpScreen(tester, const DashboardScreen(), observer: observer);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    final tile = find.ancestor(
      of: find.descendant(
        of: find.byType(GridView),
        matching: find.text(tr('airbag')),
      ),
      matching: find.byType(KitLampTile),
    );
    await tapVisible(tester, tile);
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);

    final link = find.byKey(const Key('lamp_explain_930A12'));
    expect(link, findsOneWidget);
    await tester.tap(link);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(observer.pushedNames.last, AppRoutes.codeDetail);
    final a = _args(observer);
    expect(a['code'], '930A12');
    expect(a['module'], 'airbag');
    expect(a['maker'], 'bmw');

    await tester.pump(const Duration(seconds: 9));
    await OBDService.instance.disconnect();
    await unmount(tester);
  });

  group('likely causes in the explanation', () {
    Future<void> pumpGuide(
      WidgetTester tester,
      String code, {
      String? maker,
      Locale locale = en,
    }) => pumpScreen(
      tester,
      SingleChildScrollView(
        child: DtcGuideSection(code: code, maker: maker),
      ),
      locale: locale,
      size: const Size(390, 4200),
    );

    testWidgets('a code with a group lists its causes', (tester) async {
      await pumpGuide(tester, 'P0302');
      final advice = DtcAdvice.lookup('P0302')!;
      expect(find.byKey(const Key('dtc_guide_causes')), findsOneWidget);
      for (final c in advice.causes) {
        expect(find.text(c.en), findsOneWidget);
      }
      expect(find.text(tr('dtc_guide_causes_note')), findsOneWidget);
      // No maker known: no maker heading.
      expect(find.text(tr('dtc_advice_causes_any')), findsNothing);
      expectNoException(tester);
    });

    testWidgets('[ar] a BMW gets its own common causes first', (tester) async {
      await pumpGuide(tester, 'P0302', maker: 'bmw', locale: ar);
      final advice = DtcAdvice.lookup('P0302', maker: 'bmw')!;
      expect(advice.makerCauses, isNotEmpty);
      expect(
        find.text(
          tr('dtc_advice_maker_causes', ar).replaceAll('{maker}', 'BMW'),
        ),
        findsOneWidget,
      );
      for (final c in [...advice.makerCauses, ...advice.causes]) {
        expect(find.text(c.ar), findsOneWidget);
      }
      expectNoException(tester);
    });

    testWidgets('a code known only by its system lists none', (tester) async {
      await pumpGuide(tester, 'P1234');
      expect(find.byKey(const Key('dtc_guide_causes')), findsNothing);
    });

    testWidgets('the details screen passes the maker on', (tester) async {
      await pumpScreen(
        tester,
        const CodeDetailScreen(
          code: {
            'code': 'P0302',
            'title': 'Cylinder 2 Misfire Detected',
            'severity': 'warning',
            'system': 'Engine',
            'maker': 'bmw',
          },
        ),
        size: const Size(390, 4200),
      );
      expect(
        find.text(tr('dtc_advice_maker_causes').replaceAll('{maker}', 'BMW')),
        findsOneWidget,
      );
      expectNoException(tester);
    });
  });
}
