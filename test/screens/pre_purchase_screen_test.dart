import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/localization/app_localizations.dart';
import 'package:mycar/core/services/engine_checks.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/core/services/pre_purchase.dart';
import 'package:mycar/modules/home/presentation/pages/prePurchaseScreen/pre_purchase_pdf.dart';
import 'package:mycar/modules/home/presentation/pages/prePurchaseScreen/pre_purchase_screen.dart';

import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart';

Future<(pw.Font, pw.Font)> _diskFonts() async => (
      pw.Font.ttf(ByteData.sublistView(await File(
              'assets/fonts/IBMPlexSansArabic-Regular.ttf')
          .readAsBytes())),
      pw.Font.ttf(ByteData.sublistView(
          await File('assets/fonts/IBMPlexSansArabic-Bold.ttf').readAsBytes())),
    );

const _shareChannel = MethodChannel('dev.fluttercommunity.plus/share');

void main() {
  late FakeOBDAdapter fake;

  setUpAll(loadAppFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake);
  });

  tearDown(() => fake.dispose());

  Future<void> runCheck(WidgetTester tester, {Locale locale = en}) async {
    await pumpScreen(
      tester,
      PrePurchaseScreen(loadFonts: _diskFonts),
      locale: locale,
      size: smallPhone,
    );
    await tester.tap(find.text(tr('pp_start', locale)));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  testWidgets('not connected', (tester) async {
    await pumpScreen(tester, const PrePurchaseScreen());
    expect(find.text(tr('no_obd_connected')), findsOneWidget);
    expect(find.text(tr('pp_start')), findsNothing);
  });

  group('connected', () {
    setUp(() async => OBDService.instance.initialize(MockBluetoothDevice()));

    testWidgets('a clean car: no problems reported', (tester) async {
      fake
        ..clearInfoToReturn = const ClearInfo(distanceKm: 4200, warmUps: 255)
        ..voltagesToReturn = [12.6];
      await runCheck(tester);
      expectNoException(tester);
      expect(find.text(tr('pp_level_ok')), findsOneWidget);
      expect(find.text(tr('pp_f_ok')), findsOneWidget);
    });

    testWidgets('cleared just before the sale, with a BMW airbag fault in '
        'the crash sensor: serious, both reported', (tester) async {
      fake
        ..vinToReturn = 'WBA6A0C50ED000001'
        ..dtcsToReturn = ['~P0171']
        ..clearInfoToReturn = const ClearInfo(distanceKm: 9, warmUps: 2)
        ..moduleResults = const [
          ModuleScanResult(VehicleModule.crashSensor, ModuleScanStatus.read,
              ['931C20']),
        ];
      await runCheck(tester);
      expect(fake.scannedProfile, VehicleProfile.bmw);
      expect(find.text(tr('pp_level_crit')), findsOneWidget);
      expect(find.textContaining('9 km / 2 engine warm-ups'), findsOneWidget);
      expect(find.textContaining('Crash sensor: fault codes 931C20'),
          findsOneWidget);
      expect(find.textContaining('P0171'), findsOneWidget);
    });

    testWidgets('Share as PDF hands a PDF file to the share sheet',
        (tester) async {
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _shareChannel,
        (c) async {
          calls.add(c);
          return 'dev.fluttercommunity.plus/share/unavailable';
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(_shareChannel, null));
      // share_plus writes in-memory files to the temp directory first.
      const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProvider,
        (c) async => Directory.systemTemp.path,
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProvider, null));
      fake.dtcsToReturn = ['P0300'];
      await runCheck(tester);
      await tester.scrollUntilVisible(find.text(tr('pp_share_pdf')), 200);
      await tester.runAsync(() async {
        await tester.tap(find.text(tr('pp_share_pdf')));
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      await tester.pump();
      expect(calls, isNotEmpty);
      expect(calls.last.method, 'shareFiles');
      final args = calls.last.arguments as Map;
      expect((args['mimeTypes'] as List).single, 'application/pdf');
    });

    testWidgets('[ar] fits a small phone, all in Arabic', (tester) async {
      fake.dtcsToReturn = ['P0300'];
      await runCheck(tester, locale: ar);
      expectNoException(tester);
      expect(find.text(tr('pp_level_crit', ar)), findsOneWidget);
      expect(englishLeaks(tester, allow: {'OBD', 'PDF'}), isEmpty);
    });
  });

  group('the PDF', () {
    PrePurchaseReport sample() => PrePurchaseReport(
          checkedAt: DateTime(2026, 12, 16),
          vin: 'WBA6A0C50ED000001',
          makerId: 'bmw',
          engineCodes: const ['P0300', '~P0171'],
          modules: const [
            ModuleScanResult(VehicleModule.airbag, ModuleScanStatus.read),
            ModuleScanResult(VehicleModule.abs, ModuleScanStatus.read,
                ['480A12']),
            ModuleScanResult(VehicleModule.steering, ModuleScanStatus.noReply),
          ],
          clearInfo: const ClearInfo(distanceKm: 9, warmUps: 2),
          misfires: const {
            1: MisfireCount(recent: 0, average: 0),
            4: MisfireCount(recent: 23, average: 11),
          },
          batteryVolts: 12.4,
        );

    for (final locale in [en, ar]) {
      test('[${locale.languageCode}] builds a valid PDF', () async {
        final (regular, bold) = await _diskFonts();
        final t = AppLocalizations(locale).tr;
        final bytes = await buildPrePurchasePdf(
          sample(),
          tr: t,
          rtl: locale == ar,
          regular: regular,
          bold: bold,
        );
        expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
        expect(bytes.length, greaterThan(5000));
        // Kept for a look by eye when needed.
        final out = Directory('${Directory.systemTemp.path}/mycar_pdf')
          ..createSync(recursive: true);
        File('${out.path}/pre_purchase_${locale.languageCode}.pdf')
            .writeAsBytesSync(bytes);
      });
    }
  });
}
