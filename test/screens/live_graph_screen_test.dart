import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/modules/home/presentation/pages/liveGraphScreen/live_graph_screen.dart';

import '../helpers/fake_obd_adapter.dart';
import 'helpers/screen_harness.dart';

const _sample = OBDLiveData(rpm: 2400, speedKmh: 62, coolantTempC: 88);

void main() {
  late FakeOBDAdapter fake;

  setUpAll(loadAppFonts);
  setUp(() {
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake);
  });
  tearDown(() => fake.dispose());

  Future<void> emit(WidgetTester tester, [int n = 3]) async {
    for (var i = 0; i < n; i++) {
      fake.emitLiveData(_sample);
      await tester.pump();
    }
  }

  group('rendering', () {
    for (final locale in [en, ar]) {
      testWidgets('small phone, no data yet (${locale.languageCode})', (
        tester,
      ) async {
        await pumpScreen(
          tester,
          const LiveGraphScreen(),
          locale: locale,
          size: smallPhone,
        );
        expectNoException(tester);
        expect(find.text(tr('live_data_graph', locale)), findsOneWidget);
        expect(find.text(tr('lg_ch_rpm', locale)), findsWidgets);
        // Not connected, no samples: an explicit state instead of an
        // empty chart.
        expect(find.byType(LineChart), findsNothing);
        expect(find.text(tr('obd_not_connected', locale)), findsOneWidget);
        expect(find.text(tr('disconnected', locale)), findsOneWidget);
      });

      testWidgets('small phone, with live data (${locale.languageCode})', (
        tester,
      ) async {
        await pumpScreen(
          tester,
          const LiveGraphScreen(),
          locale: locale,
          size: smallPhone,
        );
        await emit(tester);
        expectNoException(tester);
        expect(find.byType(LineChart), findsOneWidget);
        expect(find.text(tr('lg_live', locale)), findsOneWidget);
        // Legend shows the latest value of each active channel.
        expect(find.text('2400 rpm'), findsOneWidget);
        // Speed unit is localized ("km/h" / "كم/س").
        expect(find.text('62 ${tr('unit_kmh', locale)}'), findsOneWidget);
      });
    }

    for (final locale in [en, ar]) {
      testWidgets('time caption follows the LTR chart: "now" on the right '
          '(${locale.languageCode})', (tester) async {
        await pumpScreen(
          tester,
          const LiveGraphScreen(),
          locale: locale,
          size: smallPhone,
        );
        await emit(tester);
        expectNoException(tester);

        final chart = tester.getRect(find.byType(LineChart));
        final now = find.byKey(const Key('lg_now_caption'));
        final window = find.byKey(const Key('lg_window_caption'));
        expect(tester.widget<Text>(now).data, tr('lg_now', locale));
        expect(
          tester.widget<Text>(find.descendant(of: window, matching: find.byType(Text))).data,
          tr('lg_window', locale).replaceAll('{n}', '3'),
        );
        // Newest points are drawn on the right, so "now" labels the right
        // end and the window caption the left (oldest) end — in Arabic too.
        final nowRect = tester.getRect(now);
        final windowRect = tester.getRect(window);
        expect(nowRect.left, greaterThan(windowRect.right));
        expect(nowRect.right, moreOrLessEquals(chart.right, epsilon: 1));
        expect(windowRect.left, moreOrLessEquals(chart.left, epsilon: 1));
      });
    }

    testWidgets('Arabic legend: localized speed unit, LTR symbol readings', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        const LiveGraphScreen(),
        locale: ar,
        size: smallPhone,
      );
      await emit(tester);
      expectNoException(tester);

      final kmh = tr('unit_kmh', ar);
      expect(kmh, isNot('km/h'));
      expect(find.text('62 $kmh'), findsOneWidget);
      expect(find.text('62 km/h'), findsNothing);
      // Symbols stay; degree / percent signs sit on the number.
      expect(find.text('2400 rpm'), findsOneWidget);
      expect(find.text('88°C'), findsOneWidget);
      // Latin readings are laid out LTR, the Arabic-unit one RTL.
      expect(
        tester.widget<Text>(find.text('88°C')).textDirection,
        TextDirection.ltr,
      );
      expect(
        tester.widget<Text>(find.text('2400 rpm')).textDirection,
        TextDirection.ltr,
      );
      expect(
        tester.widget<Text>(find.text('62 $kmh')).textDirection,
        TextDirection.rtl,
      );
    });

    testWidgets('Arabic UI shows no untranslated English copy', (
      tester,
    ) async {
      await pumpScreen(tester, const LiveGraphScreen(), locale: ar);
      await emit(tester);
      // Units ("rpm", "km/h") are not copy.
      expect(englishLeaks(tester, allow: {'rpm'}), isEmpty);
    });
  });

  group('channels', () {
    LineChartData chartData(WidgetTester tester) =>
        tester.widget<LineChart>(find.byType(LineChart)).data;

    testWidgets('toggling a chip adds / removes its line', (tester) async {
      await pumpScreen(tester, const LiveGraphScreen());
      await emit(tester);
      expect(chartData(tester).lineBarsData, hasLength(3));

      await tester.tap(find.text(tr('lg_ch_speed')).first);
      await tester.pump();
      expect(chartData(tester).lineBarsData, hasLength(2));

      await tester.tap(find.text(tr('lg_ch_speed')).first);
      await tester.pump();
      expect(chartData(tester).lineBarsData, hasLength(3));
    });

    testWidgets('the last active channel cannot be switched off', (
      tester,
    ) async {
      await pumpScreen(tester, const LiveGraphScreen());
      await emit(tester);

      await tester.tap(find.text(tr('lg_ch_speed')).first);
      await tester.pump();
      await tester.tap(find.text(tr('lg_ch_coolant')).first);
      await tester.pump();
      expect(chartData(tester).lineBarsData, hasLength(1));

      await tester.tap(find.text(tr('lg_ch_rpm')).first);
      await tester.pump();
      expect(chartData(tester).lineBarsData, hasLength(1));
      expect(find.text(tr('select_channel')), findsNothing);
    });

    testWidgets('tooltip labels a line by its own channel, not list position', (
      tester,
    ) async {
      await pumpScreen(tester, const LiveGraphScreen());
      // Only speed has data: it is line 0 although RPM is first in the list.
      for (var i = 0; i < 3; i++) {
        fake.emitLiveData(const OBDLiveData(speedKmh: 50));
        await tester.pump();
      }
      final data = chartData(tester);
      expect(data.lineBarsData, hasLength(1));
      final bar = data.lineBarsData.single;
      final items = data.lineTouchData.touchTooltipData.getTooltipItems([
        LineBarSpot(bar, 0, bar.spots.last),
      ]);
      expect(items.single!.text, startsWith(tr('lg_ch_speed')));
      expect(items.single!.text, contains('50 km/h'));
    });

    testWidgets('Arabic tooltip: localized speed unit, LTR-isolated symbols', (
      tester,
    ) async {
      await pumpScreen(tester, const LiveGraphScreen(), locale: ar);
      await emit(tester);
      final data = chartData(tester);
      final bars = data.lineBarsData; // rpm, speed, coolant
      final items = data.lineTouchData.touchTooltipData.getTooltipItems([
        for (var i = 0; i < bars.length; i++)
          LineBarSpot(bars[i], i, bars[i].spots.last),
      ]);
      expect(items, hasLength(3));
      for (final item in items) {
        expect(item!.textDirection, TextDirection.rtl);
      }
      // Arabic unit: plain right-to-left text.
      expect(items[1]!.text, '${tr('lg_ch_speed', ar)}: 62 ${tr('unit_kmh', ar)}');
      // Latin readings sit in an LTR isolate, so "88°C" is not shown "C°88".
      expect(items[0]!.text, '${tr('lg_ch_rpm', ar)}: \u20662400 rpm\u2069');
      expect(items[2]!.text, '${tr('lg_ch_coolant', ar)}: \u206688°C\u2069');
    });
  });

  testWidgets('back arrow pops the screen', (tester) async {
    await pumpScreen(tester, const LiveGraphScreen(), pushed: true);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(LiveGraphScreen), findsNothing);
    expect(find.text(launcherText), findsOneWidget);
  });
}
