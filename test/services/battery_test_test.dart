import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/battery_test.dart';

void main() {
  test('rest voltage', () {
    expect(BatteryTest.rest(12.7), BatteryGrade.good);
    expect(BatteryTest.rest(12.4), BatteryGrade.good);
    expect(BatteryTest.rest(12.2), BatteryGrade.fair);
    expect(BatteryTest.rest(11.8), BatteryGrade.bad);
  });

  group('cranking', () {
    test('finds the dip', () {
      expect(
        BatteryTest.crankingMinimum([12.5, 12.4, 10.1, 9.8, 11.9, 14.1]),
        9.8,
      );
    });

    test('no dip means no start was seen', () {
      expect(BatteryTest.crankingMinimum([12.5, 12.4, 12.3, 12.4]), isNull);
      expect(BatteryTest.crankingMinimum([12.5]), isNull);
      expect(BatteryTest.crankingMinimum([]), isNull);
    });

    test('grades', () {
      expect(BatteryTest.cranking(10.2), BatteryGrade.good);
      expect(BatteryTest.cranking(9.6), BatteryGrade.good);
      expect(BatteryTest.cranking(9.3), BatteryGrade.fair);
      expect(BatteryTest.cranking(8.5), BatteryGrade.bad);
    });
  });

  test('charging', () {
    expect(BatteryTest.charging(14.2), ChargingState.charging);
    expect(BatteryTest.charging(13.2), ChargingState.charging);
    expect(BatteryTest.charging(13.0), ChargingState.low);
    expect(BatteryTest.charging(12.4), ChargingState.notCharging);
    expect(BatteryTest.charging(15.6), ChargingState.overcharging);
  });

  test('average', () {
    expect(BatteryTest.average([]), isNull);
    expect(BatteryTest.average([12.0, 13.0]), 12.5);
  });

  group('verdict', () {
    test('all good', () {
      expect(
        BatteryTest.verdict(
          rest: BatteryGrade.good,
          cranking: BatteryGrade.good,
          charging: ChargingState.charging,
        ),
        BatteryVerdict.ok,
      );
    });

    test('a flat battery with a dead alternator blames the alternator', () {
      expect(
        BatteryTest.verdict(
          rest: BatteryGrade.bad,
          cranking: BatteryGrade.bad,
          charging: ChargingState.notCharging,
        ),
        BatteryVerdict.alternator,
      );
    });

    test('weak cranking with good charging blames the battery', () {
      expect(
        BatteryTest.verdict(
          rest: BatteryGrade.good,
          cranking: BatteryGrade.bad,
          charging: ChargingState.charging,
        ),
        BatteryVerdict.battery,
      );
    });

    test('overcharging outranks everything', () {
      expect(
        BatteryTest.verdict(
          rest: BatteryGrade.bad,
          charging: ChargingState.overcharging,
        ),
        BatteryVerdict.overcharge,
      );
    });

    test('borderline readings say watch', () {
      expect(
        BatteryTest.verdict(
          rest: BatteryGrade.fair,
          cranking: BatteryGrade.good,
          charging: ChargingState.charging,
        ),
        BatteryVerdict.watch,
      );
      expect(
        BatteryTest.verdict(charging: ChargingState.low),
        BatteryVerdict.watch,
      );
    });

    test('skipped steps do not count against the car', () {
      expect(BatteryTest.verdict(), BatteryVerdict.ok);
    });
  });
}
