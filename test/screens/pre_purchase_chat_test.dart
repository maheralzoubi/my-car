import 'package:flutter/material.dart';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mycar/core/services/ai_mechanic_service.dart';
import 'package:mycar/core/services/engine_checks.dart';
import 'package:mycar/core/services/obd_adapter.dart';
import 'package:mycar/core/services/obd_modules.dart';
import 'package:mycar/core/services/pre_purchase.dart';
import 'package:mycar/modules/home/presentation/pages/aiMechanicScreen/pre_purchase_chat.dart';

import 'helpers/screen_harness.dart';

class _FakeService extends AiMechanicService {
  final replies = <StreamController<String>>[];
  List<AiCode>? codes;
  AiPurpose? purpose;
  AiInspection? inspection;
  List<AiTurn>? history;

  @override
  Stream<String> reply({
    required AiVehicle vehicle,
    required List<AiCode> codes,
    required List<AiTurn> history,
    required String language,
    bool scanned = true,
    AiPurpose purpose = AiPurpose.diagnosis,
    AiInspection? inspection,
  }) {
    this.codes = codes;
    this.purpose = purpose;
    this.inspection = inspection;
    this.history = history;
    final c = StreamController<String>();
    replies.add(c);
    return c.stream;
  }
}

/// A car whose codes were cleared just before the sale, with an airbag
/// fault in its own module and a steering module that would not answer.
final _report = PrePurchaseReport(
  checkedAt: DateTime(2026, 12, 16),
  vin: 'WBA6B2C55ED129731',
  makerId: 'bmw',
  engineCodes: const ['~P0420'],
  modules: const [
    ModuleScanResult(VehicleModule.airbag, ModuleScanStatus.read, ['480A12']),
    ModuleScanResult(VehicleModule.steering, ModuleScanStatus.refused),
    ModuleScanResult(VehicleModule.abs, ModuleScanStatus.read),
  ],
  readiness: const ReadinessResult(
    milOn: false,
    dtcCount: 0,
    monitors: [
      ReadinessMonitor(name: 'Catalyst', status: MonitorStatus.notReady),
      ReadinessMonitor(name: 'Misfire', status: MonitorStatus.ready),
    ],
  ),
  clearInfo: const ClearInfo(distanceKm: 12, warmUps: 2),
  batteryVolts: 12.6,
);

void main() {
  late _FakeService service;

  setUpAll(loadAppFonts);
  setUp(() => service = _FakeService());

  Future<void> pump(WidgetTester tester, {Locale locale = en}) async {
    await pumpScreen(
      tester,
      prePurchaseChat(_report, service: service),
      locale: locale,
    );
    await tester.pump();
  }

  testWidgets('asks as a buyer, with the whole check as context', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text(tr('ai_title_pp')), findsOneWidget);
    expect(service.purpose, AiPurpose.prePurchase);
    expect(service.history!.single.text, tr('ai_kickoff_pp'));

    // Engine and module codes; pending kept apart.
    expect(service.codes!.map((c) => c.code), ['P0420', '480A12']);
    expect(service.codes!.first.pending, isTrue);
    expect(service.codes!.last.module, 'airbag');

    final i = service.inspection!;
    expect(i.distanceSinceClearKm, 12);
    expect(i.warmUpsSinceClear, 2);
    expect(i.monitorsNotReady, ['Catalyst']);
    expect(i.modulesNotRead, ['steering']);
    expect(i.batteryVolts, 12.6);
    // The app's own verdict, in English for the model, worst first.
    expect(i.findings, isNotEmpty);
    expect(i.findings.every((f) => !f.contains('pp_')), isTrue,
        reason: 'findings must be text, not keys');
    await unmount(tester);
  });

  testWidgets('after the answer, buyer follow-ups are offered', (
    tester,
  ) async {
    await pump(tester);
    service.replies.last.add('The codes were cleared 12 km ago.');
    await tester.pump();
    await service.replies.last.close();
    await tester.pump();

    expect(find.text(tr('ai_suggest_pp_walk')), findsOneWidget);
    expect(find.text(tr('ai_suggest_drive')), findsNothing);
    await unmount(tester);
  });

  testWidgets('Arabic: no overflow, no English copy', (tester) async {
    await pump(tester, locale: ar);
    service.replies.last.add('مُسحت الأكواد قبل 12 كم فقط.');
    await tester.pump();
    await service.replies.last.close();
    await tester.pump();
    expectNoException(tester);
    expect(find.text(tr('ai_title_pp', ar)), findsOneWidget);
    expect(englishLeaks(tester, allow: {'BMW'}), isEmpty);
    await unmount(tester);
  });
}
