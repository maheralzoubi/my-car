import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/constants/app_routes.dart';
import 'package:mycar/core/localization/app_localizations.dart';
import 'package:mycar/core/services/dtc_history_service.dart';
import 'package:mycar/core/services/dtc_repository.dart';
import 'package:mycar/core/services/engine_checks.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/core/ui_kit/ui_kit.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/code_detail_screen.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/diagnostic_codes_screen.dart';
import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/solution_screen.dart';

import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart' as h;

// ── Wrapper ───────────────────────────────────────────────────────────────────

/// Wraps [child] with ScreenUtil + Localizations.
/// Always injects [FakeDtcRepository] so tests never hit real I/O.
Widget _wrap(Widget child, {Locale locale = const Locale('en')}) {
  return ScreenUtilInit(
    designSize: const Size(390, 844),
    minTextAdapt: true,
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: child,
      routes: {
        AppRoutes.codeDetail: (ctx) => CodeDetailScreen(
              code: (ModalRoute.of(ctx)!.settings.arguments
                      as Map<String, dynamic>?) ??
                  <String, dynamic>{},
            ),
        AppRoutes.solution: (ctx) => SolutionScreen(
              code: (ModalRoute.of(ctx)!.settings.arguments
                      as Map<String, dynamic>?) ??
                  <String, dynamic>{},
            ),
      },
    ),
  );
}

DiagnosticCodesScreen _screen() =>
    DiagnosticCodesScreen(repository: FakeDtcRepository());

/// Repository that knows nothing about [unknown] (offline, not in the DB).
class _PartialDtcRepository extends DtcRepository {
  _PartialDtcRepository(this.unknown);
  final Set<String> unknown;

  @override
  Future<String?> getDtcDescription(
    String code, {
    String languageCode = 'en',
  }) async =>
      unknown.contains(code) ? null : 'Description for $code';
}

const _shareChannel = MethodChannel('dev.fluttercommunity.plus/share');

/// Records share_plus platform calls for the current test.
List<MethodCall> _captureShares(WidgetTester tester) {
  final calls = <MethodCall>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    _shareChannel,
    (c) async {
      calls.add(c);
      return 'dev.fluttercommunity.plus/share/unavailable';
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(_shareChannel, null),
  );
  return calls;
}

void main() {
  late FakeOBDAdapter fake;

  setUp(() {
    // The screen records each scan via DtcHistoryService (SharedPreferences);
    // without an in-memory store that platform call never completes in tests.
    SharedPreferences.setMockInitialValues({});
    DtcHistoryService.instance.resetForTest();
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake);
  });

  tearDown(() {
    fake.dispose();
  });

  // ── Not connected ─────────────────────────────────────────────────────────

  group('when OBD is NOT initialized', () {
    testWidgets('shows not-connected message', (tester) async {
      // OBDService.isInitialized is false → no initialize() called.
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pump(); // let initState run

      expect(find.text('No OBD device connected'), findsOneWidget);
      expect(find.text('Connect your ELM327 adapter first'), findsOneWidget);
    });

    testWidgets('shows Go to Connection button', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pump();

      expect(find.text('Go to Connection'), findsOneWidget);
    });

    testWidgets('does NOT call getDtcs on adapter', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pump();

      expect(fake.getDtcsCalled, isFalse);
    });
  });

  // ── Connected, no codes ───────────────────────────────────────────────────

  group('when connected with no DTCs', () {
    setUp(() async {
      fake.dtcsToReturn = [];
      await OBDService.instance.initialize(MockBluetoothDevice());
    });

    testWidgets('shows loading indicator while fetching', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      // _loading is set to true synchronously before the first await in
      // _fetchDtcs — visible immediately after pumpWidget, without pumping.
      expect(find.byType(CircularProgressIndicator), findsWidgets);

      // Let the in-flight fetch (OBDService's 300 ms settle delays) finish so
      // no timers are left pending when the tree is torn down.
      await tester.pumpAndSettle();
      expect(find.text('No codes found'), findsOneWidget);
    });

    testWidgets('shows no-codes message after fetch completes', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      expect(find.text('No codes found'), findsOneWidget);
      expect(fake.getDtcsCalled, isTrue);
    });

    testWidgets('summary bar shows all zeros', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      // Summary shows "0" for critical, warning, info.
      expect(find.text('0'), findsWidgets);
    });
  });

  // ── Connected, with codes ─────────────────────────────────────────────────

  group('when connected with DTCs returned', () {
    setUp(() async {
      fake.dtcsToReturn = ['P0420', 'P0171', 'C1201'];
      await OBDService.instance.initialize(MockBluetoothDevice());
    });

    testWidgets('renders one card per DTC code', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      expect(find.text('P0420'), findsOneWidget);
      expect(find.text('P0171'), findsOneWidget);
      // C1201 is built but may be off-screen; drag the list to bring it into
      // the rendered area, then verify exactly one chip shows the code.
      // The code list is the screen's only (vertical) ListView.
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await tester.pump();
      expect(find.text('C1201'), findsOneWidget);
    });

    testWidgets('system chips show correct values', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      // P codes → Engine, C codes → Chassis
      expect(find.text('Engine'), findsWidgets);
      expect(find.text('Chassis'), findsOneWidget);
    });

    testWidgets('summary counts are non-zero', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      // Three confirmed codes. None is critical: P0420 (catalyst) is safe
      // to drive and P0171 (lean) / C1201 (chassis) are "drive carefully".
      expect(find.text('3'), findsWidgets);
      expect(find.text('0'), findsWidgets);
    });

    testWidgets('refresh button re-fetches DTCs', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      final callsBefore = fake.getDtcsCalled;
      expect(callsBefore, isTrue);

      // Tap the refresh icon.
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();

      // getDtcs was called at least once more (total ≥ 2 invocations).
      // We verify the screen is still healthy after refresh.
      expect(find.text('P0420'), findsOneWidget);
    });

    testWidgets('clear-codes button appears when there are DTCs', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.clear_all), findsOneWidget);
    });
  });

  // ── Clear codes ───────────────────────────────────────────────────────────

  group('clear codes dialog', () {
    setUp(() async {
      fake.dtcsToReturn = ['P0420'];
      await OBDService.instance.initialize(MockBluetoothDevice());
    });

    testWidgets('tapping clear icon opens confirmation dialog', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.clear_all));
      await tester.pump();

      expect(find.text('Clear Codes?'), findsOneWidget);
      expect(find.text('Clear'), findsOneWidget);
    });

    testWidgets('cancelling dialog keeps codes visible', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.clear_all));
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(fake.clearDtcsCalled, isFalse);
      expect(find.text('P0420'), findsOneWidget);
    });

    testWidgets('confirming clear calls adapter.clearDtcs and empties list',
        (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.clear_all));
      await tester.pump();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();

      expect(fake.clearDtcsCalled, isTrue);
      expect(find.text('P0420'), findsNothing);
      expect(find.text('No codes found'), findsOneWidget);
      // The header "clearing" spinner must stop once the re-scan completes.
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('failed clear shows error snackbar', (tester) async {
      fake.clearShouldFail = true;

      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.clear_all));
      await tester.pump();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to clear codes'), findsOneWidget);
      // The usual cause is the ECU refusing mode 04 with the engine
      // running: the message must say how to retry.
      expect(find.textContaining('Turn the engine off'), findsOneWidget);
      expect(find.textContaining('ignition ON'), findsOneWidget);
      expect(fake.clearDtcsCalled, isTrue);
    });
  });

  // ── Came back after clearing ──────────────────────────────────────────────

  group('a code that comes back after clearing', () {
    setUp(() async {
      fake.dtcsToReturn = ['P0420', 'P0171'];
      await OBDService.instance.initialize(MockBluetoothDevice());
    });

    Future<void> clearThenRescan(WidgetTester tester, List<String> back) async {
      await tester.tap(find.byIcon(Icons.clear_all));
      await tester.pump();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('No codes found'), findsOneWidget);

      fake.dtcsToReturn = back; // the fault sets itself again
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
    }

    testWidgets('is marked, and only that code', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();
      // Nothing was cleared yet: no marker.
      expect(find.text('Came back after clearing'), findsNothing);

      await clearThenRescan(tester, ['P0420', 'P0300']);

      expect(find.text('Came back after clearing'), findsOneWidget);
      // It sits on the P0420 card, not on the new P0300.
      final card = find.ancestor(
        of: find.text('Came back after clearing'),
        matching: find.byType(KitCard),
      );
      expect(
        find.descendant(of: card, matching: find.text('P0420')),
        findsOneWidget,
      );
    });

    testWidgets('the details screen says so and leads with it',
        (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();
      await clearThenRescan(tester, ['P0420']);

      await tester.tap(find.text('P0420'));
      await tester.pumpAndSettle();
      expect(find.text('After clearing'), findsOneWidget);
      expect(find.textContaining('Came back after it was cleared on'),
          findsOneWidget);
      expect(find.textContaining('it needs a repair'), findsOneWidget);
    });

    testWidgets('is remembered after the app restarts', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();
      await clearThenRescan(tester, []);

      DtcHistoryService.instance.resetForTest(); // app restart
      fake.dtcsToReturn = ['P0171'];
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();
      expect(find.text('Came back after clearing'), findsOneWidget);
    });

    testWidgets('a failed clear marks nothing', (tester) async {
      fake.clearShouldFail = true;
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.clear_all));
      await tester.pump();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(find.text('Came back after clearing'), findsNothing);
      expect(DtcHistoryService.instance.clearedAt('P0420'), isNull);
    });
  });

  // ── Ready for an emissions check? ─────────────────────────────────────────

  group('inspection verdict', () {
    ReadinessResult readiness(List<MonitorStatus> s, {bool mil = false}) =>
        ReadinessResult(
          milOn: mil,
          dtcCount: mil ? 1 : 0,
          monitors: [
            for (final (i, name) in ['Catalyst', 'Evap System', 'O2 Sensor']
                .indexed)
              ReadinessMonitor(name: name, status: s[i]),
          ],
        );

    Future<void> pumpWith(WidgetTester tester, ReadinessResult r) async {
      fake.readinessToReturn = r;
      await OBDService.instance.initialize(MockBluetoothDevice());
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();
    }

    const ready = MonitorStatus.ready, notReady = MonitorStatus.notReady;

    testWidgets('all complete: ready', (tester) async {
      await pumpWith(tester, readiness([ready, ready, ready]));
      expect(find.text('Ready for an emissions check?'), findsOneWidget);
      expect(find.text('Every self-test the car runs is complete.'),
          findsOneWidget);
    });

    testWidgets('two incomplete: not ready, names them, says what to do',
        (tester) async {
      await pumpWith(tester, readiness([notReady, notReady, ready]));
      expect(find.text('Not ready yet'), findsOneWidget);
      expect(find.textContaining('2 self-tests are incomplete: Catalyst, '
          'Evap'), findsOneWidget);
      expect(find.textContaining('highway drive'), findsOneWidget);
    });

    testWidgets('lamp on: would fail', (tester) async {
      await pumpWith(tester, readiness([ready, ready, ready], mil: true));
      expect(find.text('Would fail'), findsOneWidget);
    });

    testWidgets('[ar] names the monitors in Arabic', (tester) async {
      fake.readinessToReturn = readiness([notReady, notReady, ready]);
      await OBDService.instance.initialize(MockBluetoothDevice());
      await tester.pumpWidget(
        _wrap(_screen(), locale: const Locale('ar')),
      );
      await tester.pumpAndSettle();
      expect(find.text('غير جاهزة بعد'), findsOneWidget);
      expect(find.textContaining('Catalyst'), findsNothing);
    });

    testWidgets('the clear dialog warns the check will fail for days',
        (tester) async {
      fake.dtcsToReturn = ['P0420'];
      await pumpWith(tester, readiness([ready, ready, ready]));
      await tester.tap(find.byIcon(Icons.clear_all));
      await tester.pump();
      expect(find.textContaining('will not pass an emissions check'),
          findsOneWidget);
    });
  });

  // ── Codes cleared recently ────────────────────────────────────────────────

  group('codes cleared recently', () {
    const someReadiness = ReadinessResult(
      milOn: false,
      dtcCount: 0,
      monitors: [
        ReadinessMonitor(name: 'Catalyst', status: MonitorStatus.notReady),
        ReadinessMonitor(name: 'Evap System', status: MonitorStatus.notReady),
      ],
    );

    Future<void> pumpWith(WidgetTester tester, ClearInfo info) async {
      fake
        ..readinessToReturn = someReadiness
        ..clearInfoToReturn = info;
      await OBDService.instance.initialize(MockBluetoothDevice());
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();
    }

    testWidgets('a few km since clearing: warns a fault may be hidden',
        (tester) async {
      await pumpWith(tester, const ClearInfo(distanceKm: 12, warmUps: 3));
      expect(find.byKey(const Key('cleared_recently')), findsOneWidget);
      expect(find.text('Codes were cleared recently'), findsOneWidget);
      expect(find.textContaining('12 km · 3 engine warm-ups'), findsOneWidget);
      expect(find.textContaining('before a car is sold'), findsOneWidget);
    });

    testWidgets('long ago: a plain line, no warning', (tester) async {
      await pumpWith(tester, const ClearInfo(distanceKm: 8400, warmUps: 255));
      expect(find.byKey(const Key('cleared_recently')), findsNothing);
      expect(find.text('Codes last cleared: 8400 km · 255 engine warm-ups ago'),
          findsOneWidget);
    });

    testWidgets('km driven with the lamp on is shown', (tester) async {
      await pumpWith(
        tester,
        const ClearInfo(distanceKm: 900, warmUps: 40, milDistanceKm: 37),
      );
      expect(find.text('Driven 37 km with the check-engine light on.'),
          findsOneWidget);
    });

    testWidgets('a car without these PIDs shows nothing', (tester) async {
      await pumpWith(tester, const ClearInfo());
      expect(find.byKey(const Key('cleared_recently')), findsNothing);
      expect(find.byKey(const Key('clear_info_line')), findsNothing);
    });

    testWidgets('[ar] in Arabic', (tester) async {
      fake
        ..readinessToReturn = someReadiness
        ..clearInfoToReturn = const ClearInfo(distanceKm: 12, warmUps: 3);
      await OBDService.instance.initialize(MockBluetoothDevice());
      await tester.pumpWidget(_wrap(_screen(), locale: const Locale('ar')));
      await tester.pumpAndSettle();
      expect(find.text('تم مسح الأعطال مؤخراً'), findsOneWidget);
      expect(find.textContaining('12 كم'), findsOneWidget);
    });
  });

  // ── BMW advice reaches the solution screen ────────────────────────────────

  group('maker-specific advice', () {
    Future<void> openSolution(WidgetTester tester, String code) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(code));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('View Solution'), 200);
      await tester.tap(find.text('View Solution'));
      await tester.pumpAndSettle();
    }

    testWidgets('a BMW VIN brings the BMW causes', (tester) async {
      fake
        ..dtcsToReturn = ['P0171']
        ..vinToReturn = 'WBA6A0C50ED000001';
      await OBDService.instance.initialize(MockBluetoothDevice());
      await openSolution(tester, 'P0171');
      expect(find.text('Common on BMW cars'), findsOneWidget);
      expect(find.textContaining('PCV'), findsWidgets);
      expect(find.text('Other likely causes (any car)'), findsOneWidget);
    });

    testWidgets('no VIN and no chosen maker: general advice only',
        (tester) async {
      fake
        ..dtcsToReturn = ['P0171']
        ..vinToReturn = null;
      await OBDService.instance.initialize(MockBluetoothDevice());
      await openSolution(tester, 'P0171');
      expect(find.text('Common on BMW cars'), findsNothing);
      expect(find.text('Likely causes'), findsOneWidget);
    });
  });

  // ── Freeze frame → details ────────────────────────────────────────────────

  group('freeze frame', () {
    setUp(() async {
      fake.dtcsToReturn = ['P0171'];
      fake.freezeFrameToReturn = {
        'RPM': '780 rpm',
        'Speed': '0 km/h',
        'Coolant': '42°C',
        'Engine Load': '25.1%',
      };
      await OBDService.instance.initialize(MockBluetoothDevice());
    });

    testWidgets('reaches the details screen with what it says',
        (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('P0171'));
      await tester.pumpAndSettle();
      expect(find.text('When the fault happened'), findsOneWidget);
      expect(find.textContaining('780'), findsOneWidget);
      // Cold engine, standing still.
      expect(find.textContaining('The engine was still cold'), findsOneWidget);
      expect(find.text('The car was standing still with the engine idling.'),
          findsOneWidget);
      expect(find.textContaining('highway'), findsNothing);
    });

    testWidgets('no freeze frame, no section', (tester) async {
      fake.freezeFrameToReturn = {};
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('P0171'));
      await tester.pumpAndSettle();
      expect(find.text('When the fault happened'), findsNothing);
    });
  });

  // ── Filter chips ──────────────────────────────────────────────────────────

  group('filter chips', () {
    setUp(() async {
      fake.dtcsToReturn = ['P0420', 'C1201'];
      await OBDService.instance.initialize(MockBluetoothDevice());
    });

    testWidgets('selecting Engine filter hides Chassis codes', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      // The filter chip appears before the DTC cards, so .first targets it.
      await tester.tap(find.text('Engine').first);
      await tester.pump();

      expect(find.text('P0420'), findsOneWidget);
      expect(find.text('C1201'), findsNothing);
    });

    testWidgets('selecting All filter shows all codes', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      // Switch to Engine then back to All.
      await tester.tap(find.text('Engine').first);
      await tester.pump();
      await tester.tap(find.text('All').first);
      await tester.pump();

      expect(find.text('P0420'), findsOneWidget);
      expect(find.text('C1201'), findsOneWidget);
    });
  });
  // ── Export report ─────────────────────────────────────────────────────────

  group('export report', () {
    setUp(() async {
      fake.dtcsToReturn = ['P0420', '~P0171'];
      await OBDService.instance.initialize(MockBluetoothDevice());
    });

    testWidgets('shares the report as text (EN)', (tester) async {
      final shares = _captureShares(tester);
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share_outlined));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(shares, hasLength(1));
      expect(shares.single.method, 'share');
      final text = (shares.single.arguments as Map)['text'] as String;
      expect(text, contains('VEHICLE DIAGNOSTIC REPORT'));
      expect(text, contains('FAULT CODES (2 total)'));
      expect(text, contains('P0420'));
      expect(text, contains('Description for P0420'));
      expect(text, contains('PENDING CODES:'));
      expect(text, contains('[PENDING] P0171  Description for P0171'));
      expect(text, isNot(contains('~')));
    });

    testWidgets('shares the report in Arabic (AR)', (tester) async {
      final shares = _captureShares(tester);
      await tester.pumpWidget(_wrap(_screen(), locale: const Locale('ar')));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share_outlined));
      await tester.pumpAndSettle();

      expect(shares, hasLength(1));
      final text = (shares.single.arguments as Map)['text'] as String;
      expect(text, contains('تقرير تشخيص المركبة'));
      expect(text, contains('رموز الأعطال (الإجمالي: 2)'));
      expect(text, contains('[معلّق] P0171'));
      expect(text, isNot(contains('VEHICLE DIAGNOSTIC REPORT')));
      expect(text, isNot(contains('PENDING')));
    });
  });

  // ── Missing description ───────────────────────────────────────────────────

  group('code without a description', () {
    setUp(() async {
      fake.dtcsToReturn = ['P0A80', 'P0420'];
      await OBDService.instance.initialize(MockBluetoothDevice());
    });

    testWidgets('shows a localized fallback, not the bare code twice', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(DiagnosticCodesScreen(
          repository: _PartialDtcRepository({'P0A80'}),
        )),
      );
      await tester.pumpAndSettle();

      expect(find.text('P0A80'), findsOneWidget); // the code chip only
      expect(
        find.text('No description available for this code'),
        findsOneWidget,
      );
      expect(find.text('Description for P0420'), findsOneWidget);
    });

    testWidgets('Arabic fallback is in Arabic', (tester) async {
      await tester.pumpWidget(
        _wrap(
          DiagnosticCodesScreen(
            repository: _PartialDtcRepository({'P0A80'}),
          ),
          locale: const Locale('ar'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('P0A80'), findsOneWidget);
      expect(find.text('لا يتوفر وصف لهذا الرمز'), findsOneWidget);
    });
  });

  // ── Opening the detail ────────────────────────────────────────────────────

  group('opening the code detail', () {
    Future<void> openDetail(WidgetTester tester, String code) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(code).first);
      await tester.pumpAndSettle();
      expect(find.byType(CodeDetailScreen), findsOneWidget);
    }

    Finder inDetail(Finder f) =>
        find.descendant(of: find.byType(CodeDetailScreen), matching: f);

    testWidgets('a pending code stays labelled pending', (tester) async {
      fake.dtcsToReturn = ['~P0300'];
      await OBDService.instance.initialize(MockBluetoothDevice());
      await openDetail(tester, 'P0300');

      final detail = tester.widget<CodeDetailScreen>(
        find.byType(CodeDetailScreen),
      );
      expect(detail.code['pending'], isTrue);
      expect(inDetail(find.text('P0300')), findsOneWidget);
      expect(inDetail(find.text('Pending')), findsOneWidget);
      expect(
        inDetail(find.text(
            'Pending: detected but not yet confirmed by the ECU')),
        findsOneWidget,
      );
    });

    testWidgets('a confirmed code is not labelled pending', (tester) async {
      fake.dtcsToReturn = ['P0300'];
      await OBDService.instance.initialize(MockBluetoothDevice());
      await openDetail(tester, 'P0300');

      final detail = tester.widget<CodeDetailScreen>(
        find.byType(CodeDetailScreen),
      );
      expect(detail.code['pending'], isFalse);
      expect(inDetail(find.text('Pending')), findsNothing);
      expect(inDetail(find.text('Confirmed: stored by the ECU')),
          findsOneWidget);
    });
  });
  // ── Compact layout (design kit) ───────────────────────────────────────────

  group('small phone layout', () {
    setUpAll(h.loadAppFonts);

    /// Connects an adapter that also reports readiness monitors and a
    /// freeze frame, so every block of the screen is on screen.
    Future<void> connectRich(List<String> dtcs) async {
      final rich = _RichFakeAdapter()..dtcsToReturn = dtcs;
      OBDService.setTestAdapter(rich);
      addTearDown(rich.dispose);
      await OBDService.instance.initialize(MockBluetoothDevice());
    }

    /// The readiness card (with its inspection verdict) is taller than a
    /// small phone's first screen: bring the filter row into view.
    Future<void> showFilters(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        find.byKey(const Key('dtc_filter_row')),
        200,
        scrollable: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final locale in [h.en, h.ar]) {
      final lang = locale.languageCode;

      testWidgets('[$lang] codes, readiness and freeze frame fit 360x640', (
        tester,
      ) async {
        await connectRich(['P0300', '~P0171', 'C1201', 'U0140', 'B1000']);
        await h.pumpScreen(
          tester,
          _screen(),
          locale: locale,
          size: h.smallPhone,
        );
        await tester.pumpAndSettle();
        h.expectNoException(tester);

        expect(
          find.text(h.tr('dtc_codes_count_few', locale).replaceAll('{n}', '5')),
          findsOneWidget,
        );
        expect(find.text(h.tr('emissions_readiness', locale)), findsOneWidget);
        expect(find.text(h.tr('mil_on', locale)), findsOneWidget);
        expect(find.text(h.tr('export_report', locale)), findsOneWidget);
        expect(
          h.directionAt(tester, find.byType(DiagnosticCodesScreen)),
          lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );

        // Filter chips keep a 44px touch target.
        await showFilters(tester);
        final chip = find.ancestor(
          of: find.text(h.tr('all', locale)),
          matching: find.byType(InkWell),
        );
        expect(tester.getSize(chip.first).height, greaterThanOrEqualTo(44));

        // Scroll through every card (freeze frame included).
        await tester.scrollUntilVisible(
          find.text('B1000'),
          200,
          scrollable: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );
        await tester.pumpAndSettle();
        h.expectNoException(tester);
        expect(find.text(h.tr('freeze_frame_title', locale)), findsWidgets);
        expect(find.text(h.tr('view_details', locale)), findsWidgets);
      });

      testWidgets('[$lang] filter with no match shows the filter empty state', (
        tester,
      ) async {
        await connectRich(['P0300']);
        await h.pumpScreen(
          tester,
          _screen(),
          locale: locale,
          size: h.smallPhone,
        );
        await tester.pumpAndSettle();
        await showFilters(tester);

        await tester.tap(find.text(h.tr('network', locale)).first);
        await tester.pumpAndSettle();
        h.expectNoException(tester);
        expect(find.text('P0300'), findsNothing);
        expect(find.text(h.tr('dtc_filter_empty', locale)), findsOneWidget);
        // Not the "vehicle has no codes" message: the codes still exist.
        expect(find.text(h.tr('no_codes_found', locale)), findsNothing);
      });

      testWidgets('[$lang] freeze-frame readings keep their reading order', (
        tester,
      ) async {
        // The adapter's real format: symbol units sit on the number.
        final adapter = _RealFormatFreezeFrameAdapter()
          ..dtcsToReturn = ['P0300'];
        OBDService.setTestAdapter(adapter);
        addTearDown(adapter.dispose);
        await OBDService.instance.initialize(MockBluetoothDevice());
        await h.pumpScreen(
          tester,
          _screen(),
          locale: locale,
          size: h.smallPhone,
        );
        await tester.pumpAndSettle();
        h.expectNoException(tester);

        /// The freeze-frame pill whose text contains [needle].
        RenderParagraph pill(String needle) => tester.renderObject(
          find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText().contains(needle),
          ),
        );

        /// Left edge of the [n]th glyph after [needle] starts in [p].
        double leftOf(RenderParagraph p, String needle, [int n = 0]) {
          final i = p.text.toPlainText().indexOf(needle) + n;
          return p
              .getBoxesForSelection(
                TextSelection(baseOffset: i, extentOffset: i + 1),
              )
              .first
              .left;
        }

        // "91°C" / "+4.7%" read left to right, also inside Arabic text
        // (they used to show as "C°91").
        final coolant = pill('91°C');
        expect(leftOf(coolant, '91°C'), lessThan(leftOf(coolant, '91°C', 2)));
        expect(
          leftOf(coolant, '91°C', 2),
          lessThan(leftOf(coolant, '91°C', 3)),
        );
        final trim = pill('4.7%');
        expect(leftOf(trim, '4.7%'), lessThan(leftOf(trim, '4.7%', 3)));

        if (lang == 'ar') {
          // An Arabic unit stays right-to-left: the number sits to the
          // right of "كم/س".
          final kmh = h.tr('unit_kmh', locale);
          final speed = pill(kmh);
          expect(leftOf(speed, '42'), greaterThan(leftOf(speed, kmh)));
          // The label still comes first (rightmost) in Arabic.
          final label = h.tr('report_sensor_coolant', locale);
          expect(
            leftOf(coolant, label),
            greaterThan(leftOf(coolant, '91°C', 3)),
          );
        }
      });

      testWidgets('[$lang] filter chip row scrolls edge to edge', (
        tester,
      ) async {
        await connectRich(['P0300', 'U0140']);
        await h.pumpScreen(
          tester,
          _screen(),
          locale: locale,
          size: h.smallPhone,
        );
        await tester.pumpAndSettle();
        await showFilters(tester);

        final row = find.byKey(const Key('dtc_filter_row'));
        final screen = tester.getRect(find.byType(DiagnosticCodesScreen));
        final rowRect = tester.getRect(row);
        // Not clipped by the 20px content inset: it spans the full width.
        expect(rowRect.left, moreOrLessEquals(screen.left));
        expect(rowRect.right, moreOrLessEquals(screen.right));

        Rect chip(String key) => tester.getRect(
          find
              .ancestor(
                of: find.descendant(
                  of: row,
                  matching: find.text(h.tr(key, locale)),
                ),
                matching: find.byType(InkWell),
              )
              .first,
        );
        final inset = 20.w;
        final rtl = lang == 'ar';
        // The first chip lines up with the cards (leading inset).
        final all = chip('all');
        if (rtl) {
          expect(
            all.right,
            moreOrLessEquals(screen.right - inset, epsilon: 0.5),
          );
        } else {
          expect(all.left, moreOrLessEquals(screen.left + inset, epsilon: 0.5));
        }

        // Scrolled to the end, the last chip ("Network") is whole and keeps
        // (at least) the trailing inset. The shorter Arabic labels may fit
        // without scrolling.
        await tester.drag(row, Offset(rtl ? 600 : -600, 0));
        await tester.pumpAndSettle();
        final network = chip('network');
        if (rtl) {
          expect(network.left, greaterThanOrEqualTo(screen.left + inset - 0.5));
        } else {
          expect(network.right, lessThanOrEqualTo(screen.right - inset + 0.5));
          // English overflows the 360px width, so the row did scroll.
          expect(chip('all').left, lessThan(screen.left + inset - 1));
        }
        h.expectNoException(tester);
      });

      testWidgets('[$lang] not-connected state fits 360x640', (tester) async {
        await h.pumpScreen(
          tester,
          _screen(),
          locale: locale,
          size: h.smallPhone,
        );
        await tester.pump();
        h.expectNoException(tester);
        expect(find.text(h.tr('no_obd_connected', locale)), findsOneWidget);
        expect(find.text(h.tr('go_to_connection', locale)), findsOneWidget);
      });

      testWidgets('[$lang] clear dialog fits 360x640', (tester) async {
        await connectRich(['P0300', 'P0420']);
        await h.pumpScreen(
          tester,
          _screen(),
          locale: locale,
          size: h.smallPhone,
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.clear_all));
        await tester.pumpAndSettle();
        h.expectNoException(tester);
        expect(find.text(h.tr('clear_codes', locale)), findsOneWidget);
        expect(find.text(h.tr('cancel', locale)), findsOneWidget);
        expect(find.text(h.tr('clear', locale)), findsOneWidget);
      });
    }
  });
}

/// Adapter that also reports a freeze frame and readiness monitors.
class _RichFakeAdapter extends FakeOBDAdapter {
  @override
  Future<Map<String, String>> getFreezeFrame() async => {
    'RPM': '850 rpm',
    'Speed': '42 km/h',
    'Coolant': '91 °C',
    'Engine Load': '38 %',
    'Fuel Trim': '+4.7 %',
    'MAP': '35 kPa',
  };

  @override
  Future<ReadinessResult> getReadinessMonitors() async =>
      const ReadinessResult(
        milOn: true,
        dtcCount: 2,
        monitors: [
          ReadinessMonitor(name: 'Misfire', status: MonitorStatus.ready),
          ReadinessMonitor(name: 'Fuel System', status: MonitorStatus.ready),
          ReadinessMonitor(name: 'Components', status: MonitorStatus.ready),
          ReadinessMonitor(name: 'Catalyst', status: MonitorStatus.notReady),
          ReadinessMonitor(
            name: 'Heated Catalyst',
            status: MonitorStatus.notApplicable,
          ),
          ReadinessMonitor(name: 'Evap System', status: MonitorStatus.notReady),
          ReadinessMonitor(
            name: 'O2 Sensor Heater',
            status: MonitorStatus.ready,
          ),
        ],
      );
}

/// Freeze frame in the exact format the ELM327 adapter produces
/// ("91°C", "+4.7%": symbol units attached to the number).
class _RealFormatFreezeFrameAdapter extends FakeOBDAdapter {
  @override
  Future<Map<String, String>> getFreezeFrame() async => {
    'RPM': '850 rpm',
    'Speed': '42 km/h',
    'Coolant': '91°C',
    'Fuel Trim': '+4.7%',
  };
}
