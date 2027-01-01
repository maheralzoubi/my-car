/// Grading for the three-step battery and alternator test: the voltage at
/// rest, the lowest voltage while the starter turns, and the voltage with
/// the engine running. Thresholds are the usual workshop ones for a 12 V
/// lead-acid or AGM battery.
library;

enum BatteryGrade { good, fair, bad }

enum ChargingState {
  /// 13.2–15.2 V: the alternator is charging.
  charging,

  /// 12.8–13.2 V: low. Normal for a smart-charging car (BMW and many
  /// newer cars) whose battery is full — worth measuring again with more
  /// loads switched on.
  low,

  /// Below 12.8 V: the car is running off its battery.
  notCharging,

  /// Above 15.2 V: the regulator lets the voltage run too high.
  overcharging,
}

/// What the test concludes, in the order it matters.
enum BatteryVerdict { ok, watch, battery, alternator, overcharge }

abstract final class BatteryTest {
  /// Engine off: ~12.6 V is a full battery, 12.4 ~75 %, 12.0 ~25 %.
  static BatteryGrade rest(double volts) => volts >= 12.4
      ? BatteryGrade.good
      : volts >= 12.0
          ? BatteryGrade.fair
          : BatteryGrade.bad;

  /// The lowest reading while starting, or null when [samples] show no
  /// start at all (no dip of at least 0.8 V below the first reading).
  static double? crankingMinimum(List<double> samples) {
    if (samples.length < 2) return null;
    final low = samples.reduce((a, b) => a < b ? a : b);
    return samples.first - low >= 0.8 ? low : null;
  }

  /// A healthy battery stays above 9.6 V while the starter turns.
  static BatteryGrade cranking(double lowest) => lowest >= 9.6
      ? BatteryGrade.good
      : lowest >= 9.0
          ? BatteryGrade.fair
          : BatteryGrade.bad;

  static ChargingState charging(double volts) => volts > 15.2
      ? ChargingState.overcharging
      : volts >= 13.2
          ? ChargingState.charging
          : volts >= 12.8
              ? ChargingState.low
              : ChargingState.notCharging;

  static double? average(List<double> samples) => samples.isEmpty
      ? null
      : samples.reduce((a, b) => a + b) / samples.length;

  /// Overall verdict from whatever steps were measured (null = skipped).
  static BatteryVerdict verdict({
    BatteryGrade? rest,
    BatteryGrade? cranking,
    ChargingState? charging,
  }) {
    if (charging == ChargingState.overcharging) {
      return BatteryVerdict.overcharge;
    }
    if (charging == ChargingState.notCharging) return BatteryVerdict.alternator;
    if (rest == BatteryGrade.bad || cranking == BatteryGrade.bad) {
      return BatteryVerdict.battery;
    }
    if (rest == BatteryGrade.fair ||
        cranking == BatteryGrade.fair ||
        charging == ChargingState.low) {
      return BatteryVerdict.watch;
    }
    return BatteryVerdict.ok;
  }
}
