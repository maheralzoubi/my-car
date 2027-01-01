import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/constants/app_routes.dart';
import 'package:mycar/core/localization/app_localizations.dart';
import 'package:mycar/core/network/api_config.dart';
import 'package:mycar/core/services/ai_mechanic_service.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/modules/home/presentation/pages/aiMechanicScreen/ai_bubble.dart';
import 'package:mycar/modules/home/presentation/pages/aiMechanicScreen/ai_mechanic_screen.dart';

import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart';

const _bubble = ValueKey('ai-bubble');

/// The app's shape: routes by name, the bubble over the navigator.
Widget _app({Locale locale = en, String initial = AppRoutes.home}) {
  Widget page(String name) => Scaffold(
    body: Center(
      child: Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name),
            ElevatedButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const AlertDialog(content: Text('dialog')),
              ),
              child: const Text('open dialog'),
            ),
            const SizedBox(width: 200, child: TextField()),
          ],
        ),
      ),
    ),
  );
  return ScreenUtilInit(
    designSize: const Size(390, 844),
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      navigatorKey: AiBubble.navigatorKey,
      navigatorObservers: [AiBubble.observer],
      builder: (context, child) => AiBubble(child: child!),
      initialRoute: initial,
      routes: {
        AppRoutes.home: (_) => page('home'),
        AppRoutes.auth: (_) => page('auth'),
        AppRoutes.diagnosticCodes: (_) => page('codes'),
      },
    ),
  );
}

void main() {
  late FakeOBDAdapter fake;

  setUpAll(loadAppFonts);
  setUp(() {
    AiBubble.resetPosition();
    AiScanStore.latest.value = null;
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake);
    // The chat opens with a request: keep it off the real backend.
    ApiConfig.baseUrlOverride = 'http://127.0.0.1:9';
  });
  tearDown(() {
    AiScanStore.latest.value = null;
    ApiConfig.baseUrlOverride = null;
    fake.dispose();
  });

  Future<void> pump(WidgetTester tester, {Locale locale = en, String initial = AppRoutes.home}) async {
    setPhoneSurface(tester);
    await tester.pumpWidget(_app(locale: locale, initial: initial));
    await tester.pumpAndSettle();
  }

  testWidgets('floats over an ordinary screen', (tester) async {
    await pump(tester);
    expect(find.byKey(_bubble), findsOneWidget);
    expectNoException(tester);
  });

  testWidgets('stays off the sign-in screen', (tester) async {
    await pump(tester, initial: AppRoutes.auth);
    expect(find.text('auth'), findsOneWidget);
    expect(find.byKey(_bubble), findsNothing);
  });

  testWidgets('steps aside for a dialog, and comes back after', (tester) async {
    await pump(tester);
    await tester.tap(find.text('open dialog'));
    await tester.pumpAndSettle();
    expect(find.byKey(_bubble), findsNothing);
    Navigator.of(tester.element(find.text('dialog'))).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(_bubble), findsOneWidget);
  });

  testWidgets('hides while the keyboard is up', (tester) async {
    await pump(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
    addTearDown(tester.view.resetViewInsets);
    await tester.pump();
    expect(find.byKey(_bubble), findsNothing);
  });

  testWidgets('before a scan: opens a general chat that waits for a question', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(_bubble));
    await tester.pumpAndSettle();

    final chat = tester.widget<AiMechanicScreen>(find.byType(AiMechanicScreen));
    expect(chat.scanned, isFalse);
    expect(find.text(tr('ai_intro')), findsOneWidget);
    expect(find.text(tr('ai_scan_now')), findsOneWidget);
    // The chat is open: no bubble over it.
    expect(find.byKey(_bubble), findsNothing);

    // Back: the bubble returns.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(_bubble), findsOneWidget);
  });

  testWidgets('"Scan my car" goes to the scan screen', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(_bubble));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr('ai_scan_now')));
    await tester.pumpAndSettle();
    expect(find.text('codes'), findsOneWidget);
    expect(find.byKey(_bubble), findsOneWidget);
  });

  testWidgets('after a scan: shows the count and opens on those codes', (
    tester,
  ) async {
    AiScanStore.latest.value = const AiScan(
      vehicle: AiVehicle(make: 'BMW', year: '2014'),
      codes: [AiCode('P0301'), AiCode('P0420')],
    );
    await pump(tester);
    expect(
      find.descendant(of: find.byType(AiBubble), matching: find.text('2')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(_bubble));
    await tester.pumpAndSettle();
    final chat = tester.widget<AiMechanicScreen>(find.byType(AiMechanicScreen));
    expect(chat.scanned, isTrue);
    expect(chat.codes.map((c) => c.code), ['P0301', 'P0420']);
    expect(chat.vehicle.label, 'BMW 2014');
  });

  testWidgets('dragged across, it settles against the other side', (
    tester,
  ) async {
    await pump(tester);
    final before = tester.getCenter(find.byKey(_bubble));
    expect(before.dx, greaterThan(195)); // starts on the end side (LTR)

    await tester.drag(find.byKey(_bubble), const Offset(-300, -200));
    await tester.pumpAndSettle();
    final after = tester.getCenter(find.byKey(_bubble));
    expect(after.dx, lessThan(60));
    // Up by the drag, less the gesture's touch slop.
    expect(after.dy, closeTo(before.dy - 200, 20));
  });

  testWidgets('Arabic: starts on the left (the end side in RTL)', (
    tester,
  ) async {
    await pump(tester, locale: ar);
    expect(tester.getCenter(find.byKey(_bubble)).dx, lessThan(195));
  });
}
