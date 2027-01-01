import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/modules/home/presentation/pages/aiMechanicScreen/module_chat.dart';
import 'package:mycar/modules/home/presentation/pages/moduleDetailScreen/module_detail_screen.dart';

import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart';

const _toyotaVin = 'JTDKN3DU0A0123456';

/// The screen's own list, as opposed to the scrollables inside it (every
/// SelectableText has one).
final _list = find
    .descendant(of: find.byType(ListView), matching: find.byType(Scrollable))
    .first;

/// An airbag module with one fault failing now (driver squib, circuit
/// open, lamp on), and three parts watched: one failing, one not checked
/// since the codes were cleared, one fine.
const _report = ModuleReport(
  module: VehicleModule.airbag,
  address: ModuleAddress(0x780, 0x788),
  identity: {0xF197: 'SRS', 0xF187: '89170-0R100'},
  faults: [DtcRecord('B0001', 0xAF, '800113')],
  monitored: [
    DtcRecord('B0001', 0xAF, '800113'),
    DtcRecord('B0001', 0x00, '80011A'),
    DtcRecord('B0002', 0x50, '800213'),
    DtcRecord('B0010', 0x00, '801011'),
  ],
  snapshots: {'B0001': '5904800113AF0102'},
);

void main() {
  late FakeOBDAdapter fake;

  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake);
  });
  tearDown(() => fake.dispose());

  Future<void> open(
    WidgetTester tester, {
    Locale locale = en,
    String vin = _toyotaVin,
    List<VehicleModule> extraModules = const [],
  }) async {
    await OBDService.instance.initialize(MockBluetoothDevice());
    await pumpScreen(
      tester,
      ModuleDetailScreen(
        module: VehicleModule.airbag,
        title: 'Airbag',
        vin: vin,
        extraModules: extraModules,
      ),
      locale: locale,
    );
    // The read (300 ms settle + the fake's 200 ms), then the descriptions,
    // which come from the bundled dictionary: real I/O, so real time.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    }
    await tester.pump();
  }

  testWidgets('shows identity, the fault with its status and failure type, '
      'and every part the module watches', (tester) async {
    fake.reportToReturn = _report;
    await open(tester);

    expect(fake.inspected, [VehicleModule.airbag]);
    expect(find.text('Airbag — deep check'), findsOneWidget);
    expect(find.text('1 fault(s), active now'), findsOneWidget);
    expect(find.text('89170-0R100'), findsOneWidget);
    expect(find.text('Active now'), findsOneWidget);
    expect(find.text('Turns the lamp on'), findsOneWidget);
    expect(find.text('Circuit open'), findsWidgets);
    expect(find.text('This module checks 3 part(s):'), findsOneWidget);
    expect(
      find.textContaining('not checked since the last clear'),
      findsOneWidget,
    );
    // Parts are named from the fault dictionary, not left as bare codes.
    expect(find.textContaining('Driver Frontal Stage 2 Squib'), findsOneWidget);
  });

  testWidgets('a module that does not answer is said to, never shown as '
      'fine', (tester) async {
    fake.reportToReturn = const ModuleReport(
      module: VehicleModule.airbag,
      address: ModuleAddress(0x780, 0x788),
      faultsRefusal: '780 → no reply',
    );
    await open(tester);
    expect(find.text('The module did not answer.'), findsOneWidget);
    expect(find.text('No faults stored'), findsNothing);
    expect(find.text('780 → no reply'), findsOneWidget);
  });

  testWidgets('Copy puts the whole report on the clipboard', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    fake.reportToReturn = _report;
    await open(tester);
    await tester.tap(find.byTooltip('Copy'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(copied, contains('B0001 status af'));
    expect(copied, contains('Part number: 89170-0R100'));
    await tester.pump(const Duration(seconds: 5));
  });

  group('explained in plain words', () {
    const bmwVin = 'WBA6A0C50ED000001';
    // A BMW body fault, failing now and lighting the lamp: six hex digits
    // that no public list describes.
    const body = ModuleReport(
      module: VehicleModule.body,
      address: ModuleAddress.bmw(0x40),
      faults: [DtcRecord('930A12', 0x89, '930A12')],
      snapshots: {'930A12': '5904930A1289010203'},
    );

    testWidgets('a maker code says what it is, each status is a sentence, '
        'and no failure type is invented from its last digits', (
      tester,
    ) async {
      fake.reportToReturn = body;
      await open(tester, vin: bmwVin);
      expect(find.text('930A12'), findsOneWidget);
      expect(
        find.textContaining('its exact meaning is in the dealer'),
        findsOneWidget,
      );
      expect(find.textContaining('happening right now'), findsOneWidget);
      expect(find.textContaining('turns the warning lamp on'), findsOneWidget);
      expect(find.text('Short to battery'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Explain this report'),
        300,
        scrollable: _list,
      );
      expect(find.text('Explain this report'), findsOneWidget);
    });

    testWidgets('addresses and raw snapshots are folded away for the '
        'workshop', (tester) async {
      fake.reportToReturn = body;
      await open(tester, vin: bmwVin);
      expect(find.textContaining('5904930A12'), findsNothing);
      expect(find.textContaining('6F1'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Technical details (for the workshop)'),
        300,
        scrollable: _list,
      );
      await tester.tap(find.text('Technical details (for the workshop)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('5904930A12'), findsOneWidget);
      expect(find.textContaining('body: 6F1'), findsOneWidget);
    });

    test('the AI mechanic gets each fault with its module and status in '
        'words', () {
      final codes = moduleAiCodes(VehicleModule.body, body.faults);
      expect(codes.single.code, '930A12');
      expect(codes.single.module, 'body');
      expect(codes.single.pending, isFalse);
      expect(codes.single.description, contains('failing right now'));
      expect(codes.single.description, contains('turns the warning lamp on'));
      expect(codes.single.description, isNot(contains('failure type')));
    });

    test('a lamp\'s engine codes are not tagged with its module', () {
      final codes = lampAiCodes(VehicleModule.body, ['930A12', '~P0301']);
      expect(codes[0].module, 'body');
      expect(codes[1].code, 'P0301');
      expect(codes[1].module, isNull);
      expect(codes[1].pending, isTrue);
    });
  });

  group('BMW: the central crash sensor (ICM)', () {
    const bmwVin = 'WBA6A0C50ED000001';
    const clean = ModuleReport(
      module: VehicleModule.airbag,
      address: ModuleAddress.bmw(0x01),
    );
    const icm = ModuleReport(
      module: VehicleModule.crashSensor,
      address: ModuleAddress.bmw(0x1C),
      identity: {0xF187: '6870459'},
      faults: [DtcRecord('930A12', 0x09, '930A12')],
    );

    testWidgets('is read after the airbag module and shown below it, so a '
        'fault it keeps is not hidden behind a clean airbag module', (
      tester,
    ) async {
      fake.reportsByModule = {
        VehicleModule.airbag: clean,
        VehicleModule.crashSensor: icm,
      };
      await open(
        tester,
        vin: bmwVin,
        extraModules: const [VehicleModule.crashSensor],
      );
      expect(fake.inspected, [VehicleModule.airbag, VehicleModule.crashSensor]);
      expect(find.text('No faults stored'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Central crash sensor (ICM)'),
        300,
        scrollable: _list,
      );
      expect(find.text('Central crash sensor (ICM)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('930A12'),
        300,
        scrollable: _list,
      );
      expect(find.text('930A12'), findsOneWidget);
      expect(find.text('6870459'), findsOneWidget);
    });

    testWidgets('Copy carries both modules', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      fake.reportsByModule = {
        VehicleModule.airbag: clean,
        VehicleModule.crashSensor: icm,
      };
      await open(
        tester,
        vin: bmwVin,
        extraModules: const [VehicleModule.crashSensor],
      );
      await tester.tap(find.byTooltip('Copy'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(copied, contains('airbag @'));
      expect(copied, contains('crashSensor @'));
      expect(copied, contains('930A12'));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('Arabic header', (tester) async {
      fake.reportsByModule = {
        VehicleModule.airbag: clean,
        VehicleModule.crashSensor: icm,
      };
      await open(
        tester,
        locale: ar,
        vin: bmwVin,
        extraModules: const [VehicleModule.crashSensor],
      );
      await tester.scrollUntilVisible(
        find.text('حساس الصدمات المركزي (ICM)'),
        300,
        scrollable: _list,
      );
      expect(find.text('حساس الصدمات المركزي (ICM)'), findsOneWidget);
    });
  });

  testWidgets('Arabic', (tester) async {
    fake.reportToReturn = _report;
    await open(tester, locale: ar);
    expect(find.text('دائرة مفتوحة (مفصولة)'), findsWidgets);
    expect(find.text('نشط الآن'), findsOneWidget);
  });
}
