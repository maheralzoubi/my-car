import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/dtc_advice.dart';
import 'package:mycar/core/services/dtc_part_guide.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/code_detail_screen.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/dtc_guide_section.dart';

import 'helpers/screen_harness.dart';

Map<String, dynamic> _code(String code) => {
  'code': code,
  'title': 'Title of $code',
  'title_ar': 'عنوان $code',
  'severity': 'warning',
  'system': 'Engine',
  'system_ar': 'المحرك',
  'description': 'Description of $code',
  'description_ar': 'وصف $code',
};

const _tall = Size(390, 4200);

void main() {
  setUpAll(loadAppFonts);

  testWidgets('a known code is explained with its drawings', (tester) async {
    await pumpScreen(tester, CodeDetailScreen(code: _code('P0302')), size: _tall);
    final guide = DtcPartGuide.of(DtcPart.misfire);

    expect(find.byKey(const Key('dtc_guide_section')), findsOneWidget);
    expect(find.text(tr('dtc_guide_title')), findsOneWidget);
    expect(find.text(guide.name.en), findsOneWidget);
    expect(find.text(guide.what.en), findsOneWidget);
    expect(find.text(guide.fault.en), findsOneWidget);
    for (final s in guide.symptoms) {
      expect(find.text(s.en), findsOneWidget);
    }
    expect(find.text(guide.ifIgnored.en), findsOneWidget);
    expect(find.text(guide.where.en), findsOneWidget);

    // Both drawings and the car, each with its caption.
    expect(find.byKey(const Key('dtc_figure_spark_plug')), findsOneWidget);
    expect(find.byKey(const Key('dtc_figure_ignition_coil')), findsOneWidget);
    for (final f in guide.figures) {
      expect(find.text(f.caption.en), findsOneWidget);
    }
    expect(find.byKey(const Key('dtc_zone_engine')), findsOneWidget);
    expect(find.byType(SvgPicture), findsNWidgets(3));

    // A code with a group of its own is not labelled as general.
    expect(find.text(tr('dtc_guide_general')), findsNothing);
    expectNoException(tester);
  });

  testWidgets('[ar] the explanation is in Arabic', (tester) async {
    await pumpScreen(
      tester,
      CodeDetailScreen(code: _code('P0420')),
      locale: ar,
      size: _tall,
    );
    final guide = DtcPartGuide.of(DtcPart.catalyst);
    expect(find.text(tr('dtc_guide_title', ar)), findsOneWidget);
    expect(find.text(guide.name.ar), findsOneWidget);
    expect(find.text(guide.fault.ar), findsOneWidget);
    expect(find.text(guide.figures.first.caption.ar), findsOneWidget);
    expect(find.text(guide.name.en), findsNothing);
    expect(
      directionAt(tester, find.text(guide.name.ar)),
      TextDirection.rtl,
    );
    expectNoException(tester);
  });

  testWidgets('tapping a drawing opens it full screen; close returns', (
    tester,
  ) async {
    await pumpScreen(tester, CodeDetailScreen(code: _code('P0420')), size: _tall);
    expect(find.byKey(const Key('dtc_figure_viewer')), findsNothing);

    await tester.tap(find.byKey(const Key('dtc_figure_catalytic_converter')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dtc_figure_viewer')), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);

    await tester.tap(find.byTooltip(tr('close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dtc_figure_viewer')), findsNothing);
    expectNoException(tester);
  });

  testWidgets('a manufacturer code says it explains the system only', (
    tester,
  ) async {
    await pumpScreen(tester, CodeDetailScreen(code: _code('P1234')), size: _tall);
    expect(find.text(tr('dtc_guide_general')), findsOneWidget);
    expect(
      find.text(DtcPartGuide.of(DtcPart.engineGeneral).name.en),
      findsOneWidget,
    );
    expectNoException(tester);
  });

  testWidgets('a part with no usual place shows no car', (tester) async {
    await pumpScreen(tester, CodeDetailScreen(code: _code('U0100')), size: _tall);
    final guide = DtcPartGuide.of(DtcPart.network);
    expect(guide.zone, isNull);
    expect(find.text(guide.where.en), findsOneWidget);
    expect(find.text(tr('dtc_guide_where_note')), findsNothing);
    expect(find.byType(SvgPicture), findsNWidgets(guide.figures.length));
    expectNoException(tester);
  });

  testWidgets('a code that is not a trouble code gets no explanation', (
    tester,
  ) async {
    await pumpScreen(tester, CodeDetailScreen(code: _code('480A12')), size: _tall);
    expect(find.byKey(const Key('dtc_guide_section')), findsNothing);
    expectNoException(tester);
  });

  for (final locale in [en, ar]) {
    testWidgets('[${locale.languageCode}] every part fits a small phone', (
      tester,
    ) async {
      for (final part in DtcPart.values) {
        final code = switch (part) {
          DtcPart.engineGeneral => 'P1234',
          DtcPart.chassisGeneral => 'C1234',
          DtcPart.bodyGeneral => 'B1234',
          _ => _sample[part]!,
        };
        expect(DtcAdvice.lookup(code)!.part, part, reason: code);
        await pumpScreen(
          tester,
          SingleChildScrollView(child: DtcGuideSection(code: code)),
          locale: locale,
          size: const Size(320, 640),
        );
        expectNoException(tester);
      }
    });
  }
}

/// One code for each part with a group of its own.
const _sample = <DtcPart, String>{
  DtcPart.misfire: 'P0300',
  DtcPart.ignitionCoil: 'P0351',
  DtcPart.catalyst: 'P0420',
  DtcPart.evap: 'P0455',
  DtcPart.thermostat: 'P0128',
  DtcPart.overheating: 'P0217',
  DtcPart.coolantSensor: 'P0117',
  DtcPart.coolingFan: 'P0480',
  DtcPart.transmission: 'P0700',
  DtcPart.timing: 'P0011',
  DtcPart.oxygenSensor: 'P0135',
  DtcPart.fuelDelivery: 'P0087',
  DtcPart.maf: 'P0101',
  DtcPart.intakeAirTemp: 'P0113',
  DtcPart.mapSensor: 'P0106',
  DtcPart.throttle: 'P0121',
  DtcPart.idleControl: 'P0506',
  DtcPart.leanMixture: 'P0171',
  DtcPart.richMixture: 'P0172',
  DtcPart.injector: 'P0201',
  DtcPart.turbo: 'P0299',
  DtcPart.knockSensor: 'P0325',
  DtcPart.crankSensor: 'P0335',
  DtcPart.camSensor: 'P0340',
  DtcPart.glowPlug: 'P0380',
  DtcPart.egr: 'P0401',
  DtcPart.secondaryAir: 'P0411',
  DtcPart.speedSensor: 'P0500',
  DtcPart.oilPressure: 'P0521',
  DtcPart.chargingSystem: 'P0562',
  DtcPart.ecu: 'P0601',
  DtcPart.hybridBattery: 'P0A80',
  DtcPart.wheelSpeed: 'C0040',
  DtcPart.airbag: 'B0001',
  DtcPart.network: 'U0100',
};
