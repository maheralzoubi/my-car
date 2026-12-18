import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/network/api_config.dart';
import 'package:mycar/core/services/ai_mechanic_service.dart';
import 'package:mycar/core/services/engine_checks.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/modules/home/presentation/pages/aiMechanicScreen/ai_mechanic_screen.dart';
import 'package:mycar/modules/home/presentation/pages/prePurchaseScreen/pre_purchase_screen.dart';

import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart';

/// The report's way into the buyer's AI advisor. Kept apart from
/// pre_purchase_screen_test.dart, which another change owns.
void main() {
  late FakeOBDAdapter fake;

  setUpAll(loadAppFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake);
    // The chat opens with a request: keep it off the real backend.
    ApiConfig.baseUrlOverride = 'http://127.0.0.1:9';
    await OBDService.instance.initialize(MockBluetoothDevice());
  });
  tearDown(() {
    ApiConfig.baseUrlOverride = null;
    fake.dispose();
  });

  Future<void> runCheck(WidgetTester tester, {Locale locale = en}) async {
    await pumpScreen(
      tester,
      const PrePurchaseScreen(),
      locale: locale,
      size: smallPhone,
    );
    await tester.tap(find.text(tr('pp_start', locale)));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  testWidgets('opens the buyer advisor on this report', (tester) async {
    fake
      ..vinToReturn = 'WBA6A0C50ED000001'
      ..dtcsToReturn = ['~P0171']
      ..clearInfoToReturn = const ClearInfo(distanceKm: 9, warmUps: 2);
    await runCheck(tester);

    final ask = find.byKey(const ValueKey('pp-ask-ai'));
    await tester.ensureVisible(ask);
    await tester.pump();
    expect(find.text(tr('ai_open_pp')), findsOneWidget);
    await tester.tap(ask);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    final chat = tester.widget<AiMechanicScreen>(find.byType(AiMechanicScreen));
    expect(chat.purpose, AiPurpose.prePurchase);
    expect(chat.vehicle.make, 'BMW');
    expect(chat.codes.map((c) => c.code), contains('P0171'));
    expect(chat.inspection!.distanceSinceClearKm, 9);
    expect(chat.inspection!.warmUpsSinceClear, 2);
    expect(find.text(tr('ai_title_pp')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('Arabic, small phone: the button fits', (tester) async {
    fake.clearInfoToReturn = const ClearInfo(distanceKm: 4200, warmUps: 255);
    await runCheck(tester, locale: ar);
    final ask = find.byKey(const ValueKey('pp-ask-ai'));
    await tester.ensureVisible(ask);
    await tester.pump();
    expect(find.text(tr('ai_open_pp', ar)), findsOneWidget);
    expectNoException(tester);
    await unmount(tester);
  });
}
