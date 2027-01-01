import 'package:flutter_test/flutter_test.dart';
import 'package:mycar/core/services/ai_code_lookup.dart';
import 'package:mycar/core/services/ai_voice.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('codes in a question', () {
    test('found however they are written', () {
      expect(AiCodeLookup.codesIn('P0301 and p 0420, P-0171'), [
        'P0301',
        'P0420',
        'P0171',
      ]);
      expect(AiCodeLookup.codesIn('وش يعني P٠٤٢٠ وU0100؟'), ['P0420', 'U0100']);
      expect(AiCodeLookup.codesIn('P0301 P0301'), ['P0301']);
    });

    test('model names, years and part numbers are not codes', () {
      for (final text in [
        'Mercedes C 2014',
        'BMW 640i 2014',
        'part AP03012',
        'P0301X',
        'كم سعر البواجي؟',
      ]) {
        expect(AiCodeLookup.codesIn(text), isEmpty, reason: text);
      }
    });

    test('a spoken code gets back the letter speech recognition dropped', () {
      expect(
        AiCodeLookup.tidy('طلع عندي كود 0301 في السيارة', ['P0301', '480A12']),
        'طلع عندي كود P0301 في السيارة',
      );
      expect(AiCodeLookup.tidy('code P 0 4 2 0', const []), 'code P0420');
    });

    test('but never by guessing', () {
      // Not a code on this car.
      expect(AiCodeLookup.tidy('كود 0420', ['P0301']), 'كود 0420');
      // Two of them end that way.
      expect(AiCodeLookup.tidy('code 0100', ['P0100', 'U0100']), 'code 0100');
      // A number that is not said to be a code.
      expect(AiCodeLookup.tidy('دفعت 0301 ريال', ['P0301']), 'دفعت 0301 ريال');
    });

    test('described from the bundled database, in the language asked', () async {
      final en = await AiCodeLookup.describe(['P0420'], language: 'en');
      expect(en.single.description, contains('Catalyst'));
      expect(en.single.advice, isNotNull);
      final ar = await AiCodeLookup.describe(['P0420'], language: 'ar');
      expect(ar.single.description, matches(RegExp('[ء-ي]')));
    });

    test('a maker code is not given another brand\'s meaning', () async {
      final info = await AiCodeLookup.describe(['P1234'], language: 'en');
      expect(info.single.description, isNull);
      expect(info.single.toJson().containsKey('description'), isFalse);
    });
  });

  test('codes are read out letter by letter, without list marks', () {
    expect(
      AiSpeaker.speakable('• P0301: **تقطيع** في المكينة'),
      'P 0 3 0 1: تقطيع في المكينة',
    );
    expect(AiSpeaker.speakable('BMW 2014, 91°C'), 'BMW 2014, 91°C');
  });
}
