import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/constants/app_routes.dart';
import 'package:mycar/modules/home/bloc/counter/counter_bloc.dart';
import 'package:mycar/modules/home/presentation/pages/home_page.dart';

import 'helpers/screen_harness.dart';

Future<void> _pump(
  WidgetTester tester, {
  Locale locale = en,
  Size size = phonePortrait,
  RecordingObserver? observer,
}) => pumpScreen(
  tester,
  BlocProvider(create: (_) => CounterBloc(), child: const HomePage()),
  locale: locale,
  size: size,
  observer: observer,
);

void main() {
  setUpAll(loadAppFonts);

  for (final locale in [en, ar]) {
    for (final size in [phonePortrait, smallPhone]) {
      testWidgets('renders without overflow '
          '${size.width.toInt()}x${size.height.toInt()} '
          '(${locale.languageCode})', (tester) async {
        await _pump(tester, locale: locale, size: size);
        expectNoException(tester);
        for (final key in [
          'home',
          'home_welcome',
          'home_subtitle',
          'home_counter_label',
          'home_increment',
          'home_decrement',
          'roadside_assistance',
          'roadside_banner_sub',
        ]) {
          expect(find.text(tr(key, locale)), findsOneWidget, reason: key);
        }
        if (locale == ar) {
          expect(englishLeaks(tester, allow: {'mycar'}), isEmpty);
        }
      });
    }
  }

  testWidgets('counter buttons change the count', (tester) async {
    await _pump(tester);
    expect(find.text('0'), findsOneWidget);
    await tester.tap(find.text(tr('home_increment')));
    await tester.pump();
    await tester.tap(find.text(tr('home_increment')));
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.text(tr('home_decrement')));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('roadside card opens /roadside', (tester) async {
    final observer = RecordingObserver();
    await _pump(tester, observer: observer);
    await tester.tap(find.text(tr('roadside_assistance')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(observer.pushedNames.last, AppRoutes.roadside);
  });
}
