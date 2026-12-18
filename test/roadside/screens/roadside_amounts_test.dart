import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mycar/modules/roadside/data/models/service_request.dart';
import 'package:mycar/modules/roadside/data/models/service_type.dart';
import 'package:mycar/modules/roadside/presentation/bloc/roadside_bloc.dart';
import 'package:mycar/modules/roadside/presentation/bloc/roadside_event.dart';
import 'package:mycar/modules/roadside/presentation/bloc/roadside_state.dart';
import 'package:mycar/modules/roadside/presentation/pages/price_estimate_screen.dart';
import 'package:mycar/modules/roadside/presentation/pages/rating_screen.dart';
import 'package:mycar/modules/roadside/presentation/pages/request_history_screen.dart';
import 'package:mycar/modules/roadside/presentation/pages/tracking_screen.dart';
import 'package:mycar/modules/roadside/presentation/widgets/roadside_ui.dart';

import 'roadside_screen_harness.dart';

// Money, price-breakdown and date formatting of the roadside flow, and the
// amount due being the same on every screen of one request.

const _lri = '\u2066';
const _pdi = '\u2069';

/// Every Text on screen whose string contains [needle].
Iterable<String> _textsContaining(WidgetTester tester, String needle) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
    .where((s) => s.contains(needle));

/// Drops the previous screen's app so the next [pumpRoadsideScreen] starts
/// from a fresh navigator.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  group('roadsideMoney', () {
    test('whole dollars, as an LTR isolate', () {
      expect(roadsideMoney(150), '$_lri\$150$_pdi');
      expect(roadsideMoney(150.0), '$_lri\$150$_pdi');
      expect(roadsideMoney(0), '$_lri\$0$_pdi');
    });

    test('cents only when the amount has them, or when asked', () {
      expect(roadsideMoney(77.5), '$_lri\$77.50$_pdi');
      expect(roadsideMoney(80.15), '$_lri\$80.15$_pdi');
      expect(roadsideMoney(165, decimals: 2), '$_lri\$165.00$_pdi');
    });
  });

  group('RoadsidePriceBreakdown (battery jump, base fee \$65)', () {
    const service = ServiceType.batteryJump;

    void expectAddsUp(RoadsidePriceBreakdown b) {
      expect(b.baseFee, greaterThanOrEqualTo(0));
      expect(b.distanceFee, greaterThanOrEqualTo(0));
      expect(
        ((b.baseFee + b.distanceFee) * 100).round(),
        (b.total * 100).round(),
      );
    }

    test(
      'quote below the base fee: base = quote, no negative distance fee',
      () {
        final b = RoadsidePriceBreakdown.of(service, 40);
        expect(b.baseFee, 40);
        expect(b.distanceFee, 0);
        expect(b.total, 40);
        expectAddsUp(b);
      },
    );

    test('quote equal to the base fee: distance fee 0', () {
      final b = RoadsidePriceBreakdown.of(service, 65);
      expect(b.baseFee, 65);
      expect(b.distanceFee, 0);
      expect(b.total, 65);
      expect(b.decimals, 0);
      expectAddsUp(b);
    });

    test('quote above the base fee: the rest is the distance fee', () {
      final b = RoadsidePriceBreakdown.of(service, 80);
      expect(b.baseFee, 65);
      expect(b.distanceFee, 15);
      expect(b.total, 80);
      expect(b.decimals, 0);
      expectAddsUp(b);
    });

    test('cents add up exactly and switch every line to 2 decimals', () {
      final b = RoadsidePriceBreakdown.of(service, 80.15);
      expect(b.baseFee, 65);
      expect(b.distanceFee, closeTo(15.15, 1e-9));
      expect(b.total, closeTo(80.15, 1e-9));
      expect(b.decimals, 2);
      expectAddsUp(b);
    });
  });

  group('roadsideDateTime', () {
    final evening = DateTime(2026, 11, 2, 18, 40);

    test('English: month name, 12-hour clock', () {
      expect(roadsideDateTime(evening, kEn), 'Nov 2, 2026 · 6:40 PM');
      expect(
        roadsideDateTime(DateTime(2026, 1, 9, 0, 5), kEn),
        'Jan 9, 2026 · 12:05 AM',
      );
      expect(
        roadsideDateTime(DateTime(2026, 1, 9, 12, 0), kEn),
        'Jan 9, 2026 · 12:00 PM',
      );
    });

    test('Arabic: zero-padded numeric, 24-hour, LTR isolate', () {
      expect(roadsideDateTime(evening, kAr), '${_lri}02/11/2026 · 18:40$_pdi');
      expect(
        roadsideDateTime(DateTime(2026, 10, 14, 9, 5), kAr),
        '${_lri}14/10/2026 · 09:05$_pdi',
      );
    });

    test('shows local time for a UTC timestamp from the backend', () {
      final utc = DateTime.utc(2026, 11, 2, 15, 40);
      expect(roadsideDateTime(utc, kAr), roadsideDateTime(utc.toLocal(), kAr));
    });
  });

  for (final (name, locale) in [('en', kEn), ('ar', kAr)]) {
    group('[$name] screens', () {
      late GatedRoadsideRepository repo;
      late RoadsideBloc bloc;

      setUp(() => repo = GatedRoadsideRepository());

      testWidgets('a quote below the base fee never shows a negative line', (
        tester,
      ) async {
        repo.price = 40; // battery jump base fee is $65
        bloc = RoadsideBloc(repo);
        addTearDown(bloc.close);
        setUpRoadsideTestEnvironment(tester);
        await seedEstimate(tester, bloc);
        await pumpRoadsideScreen(
          tester,
          bloc: bloc,
          screen: const PriceEstimateScreen(),
          locale: locale,
        );

        expect(tester.takeException(), isNull);
        expect(
          _textsContaining(tester, '\$').where((s) => s.contains('-')),
          isEmpty,
        );
        // Base line + total show the quote; the distance fee is $0.
        expect(find.text(roadsideMoney(40)), findsNWidgets(2));
        expect(find.text(roadsideMoney(0)), findsOneWidget);
        expect(find.text(roadsideMoney(65)), findsNothing);
      });

      testWidgets(
        'estimate total, request button, tracking cash chip, receipt and '
        'history all show the amount the driver collects',
        (tester) async {
          // Quote = the created request's estimatedPrice (sampleRequest: 77.5).
          repo.price = 77.5;
          bloc = RoadsideBloc(repo);
          addTearDown(bloc.close);
          setUpRoadsideTestEnvironment(tester);
          final due = roadsideMoney(77.5);

          // Estimate: total + request button; the breakdown adds up to it.
          await seedEstimate(tester, bloc);
          await pumpRoadsideScreen(
            tester,
            bloc: bloc,
            screen: const PriceEstimateScreen(),
            locale: locale,
          );
          expect(tester.takeException(), isNull);
          expect(find.text(due), findsOneWidget, reason: 'total');
          expect(
            _textsContaining(tester, due),
            hasLength(2),
            reason: 'total + request button',
          );
          expect(find.text(roadsideMoney(65, decimals: 2)), findsOneWidget);
          expect(find.text(roadsideMoney(12.5)), findsOneWidget);

          // Tracking: the cash chip.
          bloc.add(const SubmitRequest());
          await tester.pump();
          await tester.pump();
          await pushUpdate(
            tester,
            repo,
            driverRequest(RequestStatus.driverFound),
          );
          await _unmount(tester);
          await pumpRoadsideScreen(
            tester,
            bloc: bloc,
            screen: const TrackingScreen(),
            locale: locale,
          );
          expect(tester.takeException(), isNull);
          expect(_textsContaining(tester, due), hasLength(1));

          // Rating: the receipt.
          await pushUpdate(
            tester,
            repo,
            driverRequest(RequestStatus.completed, cashCollected: true),
          );
          expect(bloc.state.phase, RoadsidePhase.rating);
          await _unmount(tester);
          await pumpRoadsideScreen(
            tester,
            bloc: bloc,
            screen: const RatingScreen(),
            locale: locale,
          );
          expect(tester.takeException(), isNull);
          expect(find.text(due), findsOneWidget);

          // History: the same request's row, with its local date.
          final done = driverRequest(
            RequestStatus.completed,
            cashCollected: true,
          );
          repo.history = [done];
          await _unmount(tester);
          await pumpRoadsideScreen(
            tester,
            bloc: bloc,
            screen: const RequestHistoryScreen(),
            locale: locale,
          );
          expect(tester.takeException(), isNull);
          expect(find.text(due), findsOneWidget);
          expect(
            find.text(roadsideDateTime(done.createdAt, locale)),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'a driver-confirmed final price wins on receipt and history',
        (tester) async {
          final base = driverRequest(
            RequestStatus.completed,
            cashCollected: true,
          );
          final finalised = ServiceRequest(
            id: base.id,
            serviceType: base.serviceType,
            customerLocation: base.customerLocation,
            customerAddress: base.customerAddress,
            estimatedPrice: base.estimatedPrice,
            finalPrice: 90,
            estimatedMinutes: base.estimatedMinutes,
            status: RequestStatus.completed,
            assignedDriver: base.assignedDriver,
            createdAt: base.createdAt,
            cashCollected: true,
          );
          bloc = RoadsideBloc(repo);
          addTearDown(bloc.close);
          setUpRoadsideTestEnvironment(tester);
          await seedSearching(tester, bloc);
          await pushUpdate(tester, repo, finalised);
          await pumpRoadsideScreen(
            tester,
            bloc: bloc,
            screen: const RatingScreen(),
            locale: locale,
          );
          expect(find.text(roadsideMoney(90)), findsOneWidget);
          expect(_textsContaining(tester, roadsideMoney(77.5)), isEmpty);

          repo.history = [finalised];
          await _unmount(tester);
          await pumpRoadsideScreen(
            tester,
            bloc: bloc,
            screen: const RequestHistoryScreen(),
            locale: locale,
          );
          expect(find.text(roadsideMoney(90)), findsOneWidget);
        },
      );
    });
  }
}
