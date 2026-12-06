import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/modules/home/presentation/pages/dtc_lookup_page.dart';

import 'helpers/screen_harness.dart';

void main() {
  setUpAll(loadAppFonts);

  for (final locale in [en, ar]) {
    final lang = locale.languageCode;

    testWidgets('[$lang] renders title, field and button on a small phone', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        const DtcLookupPage(),
        locale: locale,
        size: smallPhone,
        pushed: true,
      );
      expectNoException(tester);
      expect(find.text(tr('dtc_lookup_title', locale)), findsOneWidget);
      expect(find.text(tr('dtc_enter_code_hint', locale)), findsOneWidget);
      expect(find.text(tr('dtc_get_description', locale)), findsOneWidget);
      expect(
        directionAt(tester, find.byType(DtcLookupPage)),
        lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      );
      // Codes are typed left-to-right, also in Arabic.
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.textDirection, TextDirection.ltr);
    });

    testWidgets('[$lang] empty input shows the localized error', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        const DtcLookupPage(),
        locale: locale,
        size: smallPhone,
      );
      await tester.tap(find.text(tr('dtc_get_description', locale)));
      await tester.pump();
      expectNoException(tester);
      expect(find.text(tr('dtc_enter_code_error', locale)), findsOneWidget);
    });
  }

  testWidgets('back arrow pops', (tester) async {
    await pumpScreen(tester, const DtcLookupPage(), pushed: true);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text(launcherText), findsOneWidget);
  });
}
