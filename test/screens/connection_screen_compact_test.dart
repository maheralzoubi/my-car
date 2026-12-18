// Connection screen at small-phone size, in English and Arabic: the scan
// list (device rows, OBD chip, connected chip), every failure card and the
// connected state must lay out without overflow or exceptions.

import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/modules/home/presentation/pages/connectionScreen/connection_screen.dart';

import '../flows/helpers/flow_harness.dart' show FakeBlePlatform;
import '../helpers/elm327_sim.dart' show FakeDevice;
import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart';

void main() {
  late FakeOBDAdapter fake;

  setUpAll(() async {
    await loadAppFonts();
    // BLE ON; the scan finds an ELM327 and an unrelated speaker.
    FakeBlePlatform.install(
      devices: {
        '00:1D:A5:68:98:8B': 'OBDII',
        'AA:BB:CC:DD:EE:FF': 'JBL Flip 5',
      },
    );
  });

  setUp(() {
    fake = FakeOBDAdapter()
      ..adapterInfo = const OBDAdapterInfo(
        version: 'ELM327 v1.5',
        protocol: 'ISO 15765-4 (CAN 11/500)',
      );
    OBDService.setTestAdapter(fake);
  });

  tearDown(() => fake.dispose());

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 50 && finder.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(finder, findsWidgets);
  }

  for (final locale in [en, ar]) {
    final lang = locale.languageCode;

    testWidgets('[$lang] small phone: scan lists the adapter first as a '
        'likely OBD device, tapping it connects and marks it connected', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        const ConnectionScreen(),
        locale: locale,
        size: smallPhone,
      );
      await pumpUntil(tester, find.text('OBDII'));
      expectNoException(tester);

      expect(find.text(tr('available_devices', locale)), findsOneWidget);
      expect(find.text('1 OBD'), findsOneWidget);
      expect(find.text(tr('conn_likely_obd', locale)), findsOneWidget);
      expect(find.text(tr('conn_bt_device', locale)), findsOneWidget);
      // OBD adapters float to the top of the list.
      expect(
        tester.getTopLeft(find.text('OBDII')).dy,
        lessThan(tester.getTopLeft(find.text('JBL Flip 5')).dy),
      );
      expect(find.text(tr('btn_scanning', locale)), findsOneWidget);

      await tester.ensureVisible(find.text('OBDII'));
      await tester.pump();
      await tester.tap(find.text('OBDII'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(fake.connectCalled, isTrue);
      expect(find.text('${tr('connected_to', locale)} OBDII'), findsOneWidget);
      expect(find.text(tr('connected', locale)), findsOneWidget);
      expect(find.text(tr('conn_tap_disconnect', locale)), findsOneWidget);
      expect(
        find.text('ELM327 v1.5 · ISO 15765-4 (CAN 11/500)'),
        findsOneWidget,
      );
      expect(find.text(tr('scan_vehicle', locale)), findsOneWidget);
      expectNoException(tester);
      await unmount(tester);
    });

    for (final reason in [
      OBDFailureReason.ecuNotResponding,
      OBDFailureReason.noElmCharacteristic,
      OBDFailureReason.noStandardObdData,
    ]) {
      testWidgets('[$lang] small phone: ${reason.name} failure card (with '
          'clone hint) lays out', (tester) async {
        await pumpScreen(
          tester,
          const ConnectionScreen(),
          locale: locale,
          size: smallPhone,
        );
        fake
          ..failReason = reason
          ..failAdapterVersion = 'ELM327 v1.5';
        await OBDService.instance.initialize(FakeDevice([]));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text(tr('btn_retry', locale)), findsOneWidget);
        await tester.ensureVisible(
          find.text(tr('share_diagnostic_log', locale)),
        );
        await tester.pump();
        expectNoException(tester);
        await unmount(tester);
      });
    }

    testWidgets('[$lang] small phone: connection lost card lays out', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        const ConnectionScreen(),
        locale: locale,
        size: smallPhone,
      );
      await OBDService.instance.initialize(FakeDevice([]));
      fake.simulateDrop();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text(tr('obd_connection_lost', locale)), findsOneWidget);
      expect(find.text(tr('btn_reconnect', locale)), findsOneWidget);
      expectNoException(tester);
      await unmount(tester);
    });
  }
}
