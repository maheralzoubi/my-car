import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/services/ai_mechanic_service.dart';
import 'package:mycar/core/services/dtc_history_service.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/diagnostic_codes_screen.dart';

import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart';

/// A scan hands its codes to the AI mechanic bubble. Kept apart from
/// diagnostic_codes_screen_test.dart, which another change owns.
void main() {
  late FakeOBDAdapter fake;

  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DtcHistoryService.instance.resetForTest();
    AiScanStore.latest.value = null;
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake);
  });
  tearDown(() {
    AiScanStore.latest.value = null;
    fake.dispose();
  });

  Future<void> scan(WidgetTester tester) async {
    await OBDService.instance.initialize(MockBluetoothDevice());
    await pumpScreen(
      tester,
      DiagnosticCodesScreen(repository: FakeDtcRepository()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the car from its VIN and every code, with offline advice', (
    tester,
  ) async {
    fake.dtcsToReturn = ['P0301', '~P0420'];
    fake.vinToReturn = 'WBA6B2C55ED129731';
    await scan(tester);

    final latest = AiScanStore.latest.value!;
    expect(latest.vehicle.make, 'BMW');
    expect(latest.codes.map((c) => c.code), ['P0301', 'P0420']);
    expect(latest.codes.map((c) => c.pending), [false, true]);
    expect(latest.codes.first.description, 'Description for P0301');
    expect(latest.codes.first.advice, contains('Likely causes'));
    await unmount(tester);
  });

  testWidgets('a clean scan is recorded as clean, not as "not scanned"', (
    tester,
  ) async {
    fake.dtcsToReturn = [];
    await scan(tester);
    expect(AiScanStore.latest.value, isNotNull);
    expect(AiScanStore.latest.value!.codes, isEmpty);
    await unmount(tester);
  });
}
