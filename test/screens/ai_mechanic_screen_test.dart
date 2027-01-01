import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mycar/core/services/ai_mechanic_service.dart';
import 'package:mycar/modules/home/presentation/pages/aiMechanicScreen/ai_mechanic_screen.dart';

import 'helpers/screen_harness.dart';

/// Each [reply] call gets its own controller the test drives.
class _FakeService extends AiMechanicService {
  final calls = <List<AiTurn>>[];
  final replies = <StreamController<String>>[];
  String? language;
  AiPurpose? purpose;
  AiInspection? inspection;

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
    this.purpose = purpose;
    this.inspection = inspection;
    this.language = language;
    calls.add(history);
    final c = StreamController<String>();
    replies.add(c);
    return c.stream;
  }
}

const _vehicle = AiVehicle(vin: 'WBA6B2C55ED129731', make: 'BMW', year: '2014');
const _codes = [AiCode('P0301'), AiCode('P0171', pending: true)];

void main() {
  late _FakeService service;

  setUpAll(loadAppFonts);
  setUp(() => service = _FakeService());

  Future<void> pump(
    WidgetTester tester, {
    Locale locale = en,
    Size size = phonePortrait,
    List<AiCode> codes = _codes,
  }) async {
    await pumpScreen(
      tester,
      AiMechanicScreen(vehicle: _vehicle, codes: codes, service: service),
      locale: locale,
      size: size,
    );
    await tester.pump();
  }

  Future<void> answer(WidgetTester tester, String text) async {
    final c = service.replies.last;
    c.add(text);
    await tester.pump();
    await c.close();
    await tester.pump();
  }

  testWidgets('asks for the explanation on open and streams the answer', (
    tester,
  ) async {
    await pump(tester);
    expect(service.calls, hasLength(1));
    expect(service.calls.single.single.fromUser, isTrue);
    expect(find.text(tr('ai_kickoff')), findsOneWidget);
    expect(find.text('BMW 2014'), findsOneWidget);
    expect(find.text('P0301'), findsOneWidget);
    expect(find.text(tr('ai_thinking')), findsOneWidget);

    service.replies.last.add('Cylinder 1 ');
    await tester.pump();
    service.replies.last.add('is misfiring.');
    await tester.pump();
    expect(find.text('Cylinder 1 is misfiring.'), findsOneWidget);
    await service.replies.last.close();
    await tester.pump();

    // Done: follow-up suggestions appear.
    expect(find.text(tr('ai_suggest_drive')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a follow-up sends the whole conversation so far', (
    tester,
  ) async {
    await pump(tester);
    await answer(tester, 'Cylinder 1 is misfiring.');

    await tester.enterText(find.byType(TextField), 'Is it the coil?');
    await tester.pump();
    await tester.tap(find.byTooltip(tr('ai_send')));
    await tester.pump();

    final sent = service.calls.last;
    expect(sent.map((t) => t.fromUser), [true, false, true]);
    expect(sent[1].text, 'Cylinder 1 is misfiring.');
    expect(sent[2].text, 'Is it the coil?');
    await unmount(tester);
  });

  testWidgets('a suggestion chip asks that question', (tester) async {
    await pump(tester);
    await answer(tester, 'Cylinder 1 is misfiring.');
    await tester.tap(find.text(tr('ai_suggest_drive')));
    await tester.pump();
    expect(service.calls.last.last.text, tr('ai_suggest_drive'));
    await unmount(tester);
  });

  testWidgets('a failure explains itself, and retry asks the same again', (
    tester,
  ) async {
    await pump(tester);
    service.replies.last
      ..add('Cyl')
      ..addError(const AiMechanicException(AiFailure.cutShort));
    await tester.pump();
    await tester.pump();

    expect(find.text(tr('ai_error_cutShort')), findsOneWidget);
    // The half answer is not kept.
    expect(find.text('Cyl'), findsNothing);

    await tester.tap(find.text(tr('retry')));
    await tester.pump();
    expect(service.calls, hasLength(2));
    expect(service.calls[1].map((t) => t.text), service.calls[0].map((t) => t.text));
    await unmount(tester);
  });

  testWidgets('no key on the server: says so, no retry button', (
    tester,
  ) async {
    await pump(tester);
    service.replies.last.addError(
      const AiMechanicException(AiFailure.notConfigured),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text(tr('ai_error_notConfigured')), findsOneWidget);
    expect(find.text(tr('retry')), findsNothing);
    await unmount(tester);
  });

  testWidgets('no codes: asks whether anything is worth checking', (
    tester,
  ) async {
    await pump(tester, codes: const []);
    expect(service.calls.single.single.text, tr('ai_kickoff_no_codes'));
    await unmount(tester);
  });

  for (final locale in [en, ar]) {
    for (final size in [phonePortrait, smallPhone]) {
      testWidgets('no overflow ${size.width.toInt()}x${size.height.toInt()} '
          '(${locale.languageCode}), after an answer', (tester) async {
        await pump(tester, locale: locale, size: size);
        expect(service.language, locale.languageCode);
        await answer(tester, locale == ar ? 'المحرك يرجّ في السلندر 1.' : 'Misfire.');
        expectNoException(tester);
        if (locale == ar) {
          expect(find.text(tr('ai_title', ar)), findsOneWidget);
          expect(
            englishLeaks(tester, allow: {'BMW'}),
            isEmpty,
          );
        }
        await unmount(tester);
      });
    }
  }
}
