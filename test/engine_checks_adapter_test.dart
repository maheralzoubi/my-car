// ProductionOBDAdapter.getClearInfo / getMisfireCounts against the
// simulated ELM327.

import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/engine_checks.dart';

import 'helpers/elm327_sim.dart';

void main() {
  group('getClearInfo', () {
    test('reads warm-ups, distance, time and distance with the lamp on', () {
      const car = SimCar(
        protocol: '6',
        responses: {
          '0100': '41 00 00 00 00 01', // 0x20: the 0120 range exists
          // 0x21, 0x30, 0x31 and 0x40 (→ 0140 exists).
          '0120': '41 20 80 01 80 01',
          '0140': '41 40 00 04 00 00', // 0x4E
          '0130': '41 30 03',
          '0131': '41 31 00 0C',
          '0121': '41 21 00 00',
          '014E': '41 4E 00 2D',
        },
      );
      sim(car, (rig) {
        final info = rig.drive(rig.adapter.getClearInfo());
        expect(info.warmUps, 3);
        expect(info.distanceKm, 12);
        expect(info.milDistanceKm, 0);
        expect(info.minutes, 45);
        expect(info.recentlyCleared, isTrue);
      });
    });

    test('a car that reports none of them gives an empty result', () {
      const car = SimCar(
        protocol: '6',
        responses: {'0100': '41 00 00 00 00 01', '0120': '41 20 00 00 00 00'},
      );
      sim(car, (rig) {
        final info = rig.drive(rig.adapter.getClearInfo());
        expect(info.isEmpty, isTrue);
        expect(info.recentlyCleared, isFalse);
      });
    });
  });

  group('getMisfireCounts', () {
    test('reads the counters of every supported cylinder (multi-frame)', () {
      const car = SimCar(
        protocol: '6',
        responses: {
          '0100': '41 00 00 00 00 00',
          // A2 and A3: cylinders 1 and 2.
          '06A0': '46 A0 60 00 00 00',
          // Two records, 19 bytes over three ISO-TP frames:
          // A2 0B 24 0003 0000 FFFF (average 3), A2 0C 24 0007 … (recent 7).
          '06A2': '013\n0:46A20B240003\n1:0000FFFFA20C24\n2:00070000FFFF',
          '06A3': '46A30C2400000000FFFF',
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final counts = rig.drive(rig.adapter.getMisfireCounts());
        expect(rig.commandsAfter(skip), ['06A0', '06A2', '06A3']);
        expect(counts.keys, [1, 2]);
        expect(counts[1]!.average, 3);
        expect(counts[1]!.recent, 7);
        expect(counts[2]!.recent, 0);
        expect(MisfireCheck.worstCylinder(counts), 1);
      });
    });

    test('no mode 06: empty, and no per-cylinder requests', () {
      const car = SimCar(
        protocol: '6',
        responses: {'0100': '41 00 00 00 00 00'},
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        expect(rig.drive(rig.adapter.getMisfireCounts()), isEmpty);
        expect(rig.commandsAfter(skip), ['06A0']);
      });
    });
  });
}
