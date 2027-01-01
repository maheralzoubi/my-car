import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/localization/app_localizations.dart';
import 'package:mycar/core/services/dtc_advice.dart';
import 'package:flutter/material.dart';

void main() {
  group('lookup', () {
    test('malformed codes get no advice', () {
      for (final bad in ['', 'P03', 'X0300', 'P4300', 'P03000', 'hello']) {
        expect(DtcAdvice.lookup(bad), isNull, reason: bad);
      }
    });

    test('normalizes case, spaces and the pending "~" prefix', () {
      for (final raw in ['p0457', ' P0457 ', '~P0457']) {
        expect(DtcAdvice.lookup(raw)?.match, DtcAdviceMatch.exact, reason: raw);
      }
    });

    test('exact entry wins over its family', () {
      // P0455 sits inside the EVAP family but has its own entry.
      final a = DtcAdvice.lookup('P0455')!;
      expect(a.match, DtcAdviceMatch.exact);
      expect(a.note, isNotNull);
    });

    test('a loose fuel cap is safe to drive and clears itself', () {
      final a = DtcAdvice.lookup('P0457')!;
      expect(a.urgency, DtcUrgency.ok);
      expect(a.clearing, DtcClearing.selfClears);
      expect(a.fixer, DtcFixer.owner);
      expect(a.severity, 'info');
    });

    test('single-cylinder misfires share the family advice', () {
      for (final c in ['P0301', 'P0304', 'P030C']) {
        final a = DtcAdvice.lookup(c)!;
        expect(a.match, DtcAdviceMatch.family, reason: c);
        expect(a.urgency, DtcUrgency.soon, reason: c);
      }
      // P0313+ is not a cylinder misfire.
      expect(DtcAdvice.lookup('P0313')!.match, DtcAdviceMatch.general);
    });

    test('overheating and oil pressure say stop', () {
      for (final c in ['P0217', 'P0520', 'P0524']) {
        final a = DtcAdvice.lookup(c)!;
        expect(a.urgency, DtcUrgency.stop, reason: c);
        expect(a.severity, 'critical', reason: c);
      }
    });

    test('catalyst codes are drivable', () {
      for (final c in ['P0420', 'P0430']) {
        expect(DtcAdvice.lookup(c)!.urgency, DtcUrgency.ok, reason: c);
      }
    });

    test('airbag codes stay stored until cleared', () {
      final a = DtcAdvice.lookup('B0001')!;
      expect(a.match, DtcAdviceMatch.family);
      expect(a.clearing, DtcClearing.mustClear);
    });

    test('network codes', () {
      expect(DtcAdvice.lookup('U0100')!.clearing, DtcClearing.clearToTest);
      expect(DtcAdvice.lookup('U0100')!.severity, isNull);
      expect(DtcAdvice.lookup('U0001')!.match, DtcAdviceMatch.family);
      expect(DtcAdvice.lookup('U0300')!.note, isNotNull); // needs coding
    });

    test('manufacturer codes only ever get general advice', () {
      for (final c in [
        'P1000', 'P1301', 'P3000', 'P33FF', //
        'B1000', 'B2000', 'C1201', 'C2000', 'U1000', 'U2100',
      ]) {
        expect(DtcAdvice.lookup(c)!.match, DtcAdviceMatch.general, reason: c);
      }
      // P34xx is SAE-defined again.
      expect(DtcAdvice.lookup('P3400')!.match, isNot(DtcAdviceMatch.exact));
    });
  });

  group('maker-specific advice', () {
    test('BMW adds its own known causes to SAE codes', () {
      final a = DtcAdvice.lookup('P0171', maker: 'bmw')!;
      expect(a.maker, 'bmw');
      expect(a.makerCauses, isNotEmpty);
      expect(a.makerCauses.first.en, contains('PCV'));
      // The general causes are still there, and the match level unchanged.
      expect(a.causes, DtcAdvice.lookup('P0171')!.causes);
      expect(a.match, DtcAdviceMatch.family);
    });

    test('exact entries keep their own advice under the overlay', () {
      final a = DtcAdvice.lookup('P0300', maker: 'bmw')!;
      expect(a.match, DtcAdviceMatch.exact);
      expect(a.makerCauses, isNotEmpty);
      expect(a.note, isNotNull);
    });

    test('the battery block carries the registration note', () {
      expect(DtcAdvice.lookup('P0562', maker: 'bmw')!.makerNote, isNotNull);
    });

    test('no maker, another maker, or an uncovered code: nothing added', () {
      expect(DtcAdvice.lookup('P0171')!.makerCauses, isEmpty);
      expect(DtcAdvice.lookup('P0171', maker: 'toyota')!.makerCauses, isEmpty);
      expect(DtcAdvice.lookup('P0420', maker: 'bmw')!.makerCauses, isEmpty);
      expect(DtcAdvice.lookup('P0420', maker: 'bmw')!.maker, isNull);
    });

    test('never on manufacturer codes, whose meaning BMW sets itself', () {
      final a = DtcAdvice.lookup('P1171', maker: 'bmw')!;
      expect(a.maker, isNull);
      expect(a.match, DtcAdviceMatch.general);
    });

    test('display name', () {
      expect(DtcAdvice.makerName('bmw'), 'BMW');
      expect(DtcAdvice.makerName('toyota'), isNull);
      expect(DtcAdvice.makerName(null), isNull);
    });

    test('every BMW text is in both languages', () {
      final arabic = RegExp(r'[؀-ۿ]');
      for (var n = 0; n < 0x1000; n++) {
        final c = 'P${n.toRadixString(16).toUpperCase().padLeft(4, '0')}';
        final a = DtcAdvice.lookup(c, maker: 'bmw')!;
        for (final t in [...a.makerCauses, if (a.makerNote != null) a.makerNote!]) {
          expect(arabic.hasMatch(t.ar), isTrue, reason: '$c: ${t.ar}');
          expect(arabic.hasMatch(t.en), isFalse, reason: '$c: ${t.en}');
        }
      }
    });
  });

  group('every well-formed code', () {
    final arabic = RegExp(r'[؀-ۿ]');
    final codes = [
      for (final letter in ['P', 'C', 'B', 'U'])
        for (var n = 0; n < 0x4000; n++)
          '$letter${n.toRadixString(16).toUpperCase().padLeft(4, '0')}',
    ];

    test('gets advice with causes in both languages', () {
      for (final c in codes) {
        final a = DtcAdvice.lookup(c);
        expect(a, isNotNull, reason: c);
        expect(a!.causes, isNotEmpty, reason: c);
        for (final t in [...a.causes, ...a.checks, if (a.note != null) a.note!]) {
          expect(t.en.trim(), isNotEmpty, reason: c);
          expect(arabic.hasMatch(t.ar), isTrue, reason: '$c: ${t.ar}');
          expect(arabic.hasMatch(t.en), isFalse, reason: '$c: ${t.en}');
        }
      }
    });

    test('every enum value has its strings in both languages', () {
      final en = AppLocalizations(const Locale('en'));
      final ar = AppLocalizations(const Locale('ar'));
      final keys = [
        for (final u in DtcUrgency.values) ...[
          'dtc_urgency_${u.name}',
          'dtc_urgency_${u.name}_sub',
        ],
        for (final c in DtcClearing.values) 'dtc_clearing_${c.name}',
        for (final f in DtcFixer.values) 'dtc_fixer_${f.name}',
        for (final m in DtcAdviceMatch.values) 'dtc_advice_match_${m.name}',
      ];
      for (final k in keys) {
        expect(en.tr(k), isNot(k), reason: k);
        expect(arabic.hasMatch(ar.tr(k)), isTrue, reason: k);
      }
    });
  });
}
