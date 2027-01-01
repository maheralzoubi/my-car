import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/engine_checks.dart';

void main() {
  group('ClearInfo', () {
    test('recent when under 100 km or under 10 warm-ups', () {
      expect(const ClearInfo(distanceKm: 12).recentlyCleared, isTrue);
      expect(const ClearInfo(warmUps: 4).recentlyCleared, isTrue);
      expect(const ClearInfo(distanceKm: 99, warmUps: 50).recentlyCleared,
          isTrue);
      expect(const ClearInfo(distanceKm: 4000, warmUps: 200).recentlyCleared,
          isFalse);
      expect(const ClearInfo().recentlyCleared, isFalse);
      expect(const ClearInfo().isEmpty, isTrue);
    });
  });

  group('Mode06', () {
    test('parses 9-byte records and drops a partial one', () {
      final r = Mode06.parse([
        0xA2, 0x0B, 0x24, 0x00, 0x03, 0x00, 0x00, 0xFF, 0xFF, //
        0xA2, 0x0C, 0x24, 0x01, 0x00, 0x00, 0x00, 0xFF, 0xFF, //
        0xA2, 0x0C, // partial
      ]);
      expect(r, hasLength(2));
      expect(r[0].tid, 0x0B);
      expect(r[0].value, 3);
      expect(r[1].value, 256);
      expect(r[1].max, 0xFFFF);
    });

    test('support bitmap', () {
      expect(Mode06.supported(0xA0, [0x60, 0, 0, 0]), {0xA2, 0xA3});
      expect(Mode06.supported(0xA0, [0x80, 0, 0, 0x01]), {0xA1, 0xC0});
      expect(Mode06.supported(0xA0, [0, 0, 0, 0]), isEmpty);
    });

    test('misfires per cylinder, other monitors ignored', () {
      final m = Mode06.misfires(const [
        Mode06Record(0xA2, 0x0B, 0x24, 2, 0, 0xFFFF),
        Mode06Record(0xA2, 0x0C, 0x24, 5, 0, 0xFFFF),
        Mode06Record(0xA5, 0x0C, 0x24, 40, 0, 0xFFFF),
        Mode06Record(0xA1, 0x0C, 0x24, 99, 0, 0xFFFF), // general, not a cyl
        Mode06Record(0x01, 0x01, 0x0A, 7, 0, 10), // O2 sensor monitor
      ]);
      expect(m.keys, unorderedEquals([1, 4]));
      expect(m[1]!.average, 2);
      expect(m[1]!.recent, 5);
      expect(m[4]!.worst, 40);
      expect(MisfireCheck.level(m[1]!), MisfireLevel.few);
      expect(MisfireCheck.level(m[4]!), MisfireLevel.many);
      expect(MisfireCheck.level(const MisfireCount(recent: 0, average: 0)),
          MisfireLevel.none);
      expect(MisfireCheck.worstCylinder(m), 4);
      expect(
        MisfireCheck.worstCylinder({1: const MisfireCount(recent: 0)}),
        isNull,
      );
    });
  });

  group('FuelTrimCheck', () {
    TrimReading t(double? b1, [double? b2]) =>
        TrimReading(bank1: b1, bank2: b2);

    test('normal', () {
      expect(FuelTrimCheck.verdict(t(3, -2), t(1, 0)), TrimVerdict.normal);
    });

    test('lean at idle only: vacuum leak', () {
      expect(FuelTrimCheck.verdict(t(18, 17), t(4, 5)), TrimVerdict.vacuumLeak);
    });

    test('lean at idle and raised: fuel delivery / MAF', () {
      expect(
          FuelTrimCheck.verdict(t(18, 17), t(15, 16)), TrimVerdict.leanOverall);
      // No raised reading: can't tell a leak from fuel delivery.
      expect(FuelTrimCheck.verdict(t(18)), TrimVerdict.leanOverall);
    });

    test('rich', () {
      expect(FuelTrimCheck.verdict(t(-15, -14)), TrimVerdict.rich);
    });

    test('one bank only', () {
      expect(FuelTrimCheck.verdict(t(2, 19)), TrimVerdict.oneBank);
      expect(FuelTrimCheck.offBank(t(2, 19)), 2);
      expect(FuelTrimCheck.offBank(t(-16, 1)), 1);
    });

    test('no data', () {
      expect(FuelTrimCheck.verdict(const TrimReading()), TrimVerdict.unknown);
    });

    test('average adds short and long term per sample', () {
      final r = TrimReading.average(
        [(2.0, 10.0), (4.0, 10.0)],
        [(null, null)],
      );
      expect(r.bank1, 13.0);
      expect(r.bank2, isNull);
    });
  });
}
