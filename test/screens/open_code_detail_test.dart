import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/constants/app_routes.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/open_code_detail.dart';
import 'package:mycar/modules/home/presentation/pages/dtc_lookup_page.dart';
import 'package:mycar/modules/home/presentation/pages/historyScreen/history_screen.dart';

import 'helpers/screen_harness.dart';

Map<String, dynamic> _args(RecordingObserver observer) =>
    observer.pushed.last.settings.arguments as Map<String, dynamic>;

void main() {
  setUpAll(loadAppFonts);

  test('severity follows the advice, then the shape of the code', () {
    expect(dtcSeverityFor('P0217'), 'critical'); // overheating: stop
    expect(dtcSeverityFor('P0455'), 'info'); // loose fuel cap: safe
    expect(dtcSeverityFor('P0302'), 'warning');
    expect(hasCodeDetail('~p0420'), isTrue);
    expect(hasCodeDetail('480A12'), isFalse);
  });

  testWidgets('history: a stored code opens its details', (tester) async {
    SharedPreferences.setMockInitialValues({
      'dtc_history_v1': jsonEncode([
        {
          'scannedAt': DateTime.now()
              .subtract(const Duration(hours: 2))
              .toIso8601String(),
          'mileageKm': 42000.0,
          'codes': ['P0420', '~P0171'],
        },
      ]),
    });
    final observer = RecordingObserver();
    await pumpScreen(tester, const HistoryScreen(), observer: observer);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // The pending code is listed, and opened, without its '~'.
    await tester.tap(find.byKey(const Key('history_code_P0171')));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(observer.pushedNames.last, AppRoutes.codeDetail);
    final args = _args(observer);
    expect(args['code'], 'P0171');
    expect(args['severity'], isNotNull);
    expect(args['title'], isA<String>());
    expect(args['system'], tr('dtc_cat_p'));
    expectNoException(tester);
  });

  for (final locale in [en, ar]) {
    testWidgets('[${locale.languageCode}] lookup: the result offers the '
        'illustrated explanation', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final observer = RecordingObserver();
      await pumpScreen(
        tester,
        const DtcLookupPage(),
        locale: locale,
        size: smallPhone,
        observer: observer,
      );
      expect(find.byKey(const Key('dtc_lookup_explain')), findsNothing);

      await tester.enterText(find.byType(TextField), 'p0420');
      await tester.tap(find.text(tr('dtc_get_description', locale)));
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(find.text(tr('dtc_guide_open', locale)), findsOneWidget);
      expectNoException(tester);

      await tester.ensureVisible(find.byKey(const Key('dtc_lookup_explain')));
      await tester.tap(find.byKey(const Key('dtc_lookup_explain')));
      await tester.pumpAndSettle();
      expect(observer.pushedNames.last, AppRoutes.codeDetail);
      expect(_args(observer)['code'], 'P0420');
      expect(_args(observer)['description'], isA<String>());
    });
  }
}
