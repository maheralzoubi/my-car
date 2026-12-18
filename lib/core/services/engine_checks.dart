/// Standard OBD-II checks that read more than the fault list:
///
/// * [ClearInfo] — how long ago the codes were cleared (PIDs 0130, 0131,
///   014E, 0121). A car whose codes were cleared a few kilometres ago may
///   be hiding a fault: the classic trick before selling a car.
/// * [Mode06] — the engine computer's own test results; here the per
///   cylinder misfire counters (OBDMID A2–AD), which count misfires long
///   before a P030x code is set.
/// * [FuelTrimCheck] — what the fuel trims say about the mixture: a vacuum
///   leak, weak fuel delivery, a rich injector, one bank only.
library;

// ── Codes cleared recently ─────────────────────────────────────────────────

class ClearInfo {
  const ClearInfo({
    this.warmUps,
    this.distanceKm,
    this.minutes,
    this.milDistanceKm,
  });

  /// PID 0130: engine warm-ups since the codes were cleared (0–255).
  final int? warmUps;

  /// PID 0131: km driven since the codes were cleared (0–65 535).
  final int? distanceKm;

  /// PID 014E: engine-running minutes since the codes were cleared.
  final int? minutes;

  /// PID 0121: km driven with the check-engine lamp on.
  final int? milDistanceKm;

  bool get isEmpty =>
      warmUps == null &&
      distanceKm == null &&
      minutes == null &&
      milDistanceKm == null;

  /// Below either of these the codes count as cleared recently: a normal
  /// week of driving passes both.
  static const recentKm = 100;
  static const recentWarmUps = 10;

  /// The codes (or the engine computer's memory, e.g. by disconnecting
  /// the battery) were cleared only a short drive ago.
  bool get recentlyCleared =>
      (distanceKm != null && distanceKm! < recentKm) ||
      (warmUps != null && warmUps! < recentWarmUps);
}

// ── Mode 06 ────────────────────────────────────────────────────────────────

/// One test result from service 06 on CAN (SAE J1979): the monitor
/// (OBDMID), the test (TID), the unit and scaling (UASID), and the value
/// with its limits.
class Mode06Record {
  const Mode06Record(this.mid, this.tid, this.uasid, this.value, this.min,
      this.max);

  final int mid;
  final int tid;
  final int uasid;
  final int value;
  final int min;
  final int max;
}

abstract final class Mode06 {
  /// OBDMIDs of the misfire monitor for cylinders 1–12.
  static const firstCylinderMid = 0xA2;
  static const lastCylinderMid = 0xAD;

  /// Misfire TIDs: 0B = average (EWMA) over the last 10 driving cycles,
  /// 0C = this or the last driving cycle.
  static const tidAverage = 0x0B;
  static const tidRecent = 0x0C;

  /// The test records in one mode-06 reply's data bytes (after the 0x46):
  /// 9 bytes each — OBDMID, TID, UASID, value, min, max (16-bit each).
  /// A trailing partial record is dropped.
  static List<Mode06Record> parse(List<int> data) => [
        for (var i = 0; i + 9 <= data.length; i += 9)
          Mode06Record(
            data[i],
            data[i + 1],
            data[i + 2],
            data[i + 3] << 8 | data[i + 4],
            data[i + 5] << 8 | data[i + 6],
            data[i + 7] << 8 | data[i + 8],
          ),
      ];

  /// OBDMIDs a "46 A0 b1 b2 b3 b4" support reply says are there
  /// (bit 7 of b1 = A1 … bit 0 of b4 = C0).
  static Set<int> supported(int base, List<int> bitmap) => {
        for (var byte = 0; byte < bitmap.length && byte < 4; byte++)
          for (var bit = 0; bit < 8; bit++)
            if (bitmap[byte] & (0x80 >> bit) != 0) base + 1 + byte * 8 + bit,
      };

  /// Per-cylinder misfire counters out of [records].
  static Map<int, MisfireCount> misfires(Iterable<Mode06Record> records) {
    final out = <int, MisfireCount>{};
    for (final r in records) {
      if (r.mid < firstCylinderMid || r.mid > lastCylinderMid) continue;
      final cyl = r.mid - firstCylinderMid + 1;
      final old = out[cyl] ?? const MisfireCount();
      out[cyl] = switch (r.tid) {
        tidRecent => MisfireCount(recent: r.value, average: old.average),
        tidAverage => MisfireCount(recent: old.recent, average: r.value),
        _ => old,
      };
    }
    return out;
  }
}

class MisfireCount {
  const MisfireCount({this.recent, this.average});

  /// Misfires this (or the last) driving cycle.
  final int? recent;

  /// Average over the last 10 driving cycles.
  final int? average;

  int get worst => [recent ?? 0, average ?? 0].reduce((a, b) => a > b ? a : b);
}

enum MisfireLevel { none, few, many }

abstract final class MisfireCheck {
  /// At or above this many misfires per cycle a cylinder needs looking at.
  static const many = 10;

  static MisfireLevel level(MisfireCount c) => c.worst == 0
      ? MisfireLevel.none
      : c.worst < many
          ? MisfireLevel.few
          : MisfireLevel.many;

  /// The cylinder with the most misfires, when any has some.
  static int? worstCylinder(Map<int, MisfireCount> counts) {
    int? best;
    for (final e in counts.entries) {
      if (e.value.worst == 0) continue;
      if (best == null || e.value.worst > counts[best]!.worst) best = e.key;
    }
    return best;
  }
}

// ── Fuel trims ─────────────────────────────────────────────────────────────

/// Total fuel trim (short + long term, %) per bank; null for a bank the
/// engine does not have or did not report.
class TrimReading {
  const TrimReading({this.bank1, this.bank2});

  final double? bank1;
  final double? bank2;

  /// Averages per bank over live-data samples of (short, long) trims.
  static TrimReading average(
    List<(double?, double?)> bank1,
    List<(double?, double?)> bank2,
  ) {
    double? avg(List<(double?, double?)> s) {
      final totals = [
        for (final (st, lt) in s)
          if (st != null || lt != null) (st ?? 0) + (lt ?? 0),
      ];
      return totals.isEmpty
          ? null
          : totals.reduce((a, b) => a + b) / totals.length;
    }

    return TrimReading(bank1: avg(bank1), bank2: avg(bank2));
  }

  bool get isEmpty => bank1 == null && bank2 == null;
}

enum TrimVerdict {
  /// Within ±10 %: the mixture is fine.
  normal,

  /// Lean at idle but fine at 2 500 rpm: unmetered air — a vacuum leak.
  vacuumLeak,

  /// Lean at idle and at 2 500 rpm: not enough fuel (pump, filter) or an
  /// air-flow sensor that reads low.
  leanOverall,

  /// Rich: a leaking injector, high fuel pressure, a dirty air-flow sensor.
  rich,

  /// One bank off, the other fine: something on that bank only (intake
  /// gasket, injector, oxygen sensor).
  oneBank,

  /// Not enough data.
  unknown,
}

abstract final class FuelTrimCheck {
  /// Beyond ±10 % total trim the engine computer is working hard to
  /// correct the mixture.
  static const limit = 10.0;

  /// Verdict from a reading at idle and, when taken, one at ~2 500 rpm.
  static TrimVerdict verdict(TrimReading idle, [TrimReading? raised]) {
    if (idle.isEmpty) return TrimVerdict.unknown;
    bool lean(double? v) => v != null && v > limit;
    bool rich(double? v) => v != null && v < -limit;
    bool off(double? v) => lean(v) || rich(v);

    final b1 = idle.bank1, b2 = idle.bank2;
    if (b1 != null && b2 != null && off(b1) != off(b2)) {
      return TrimVerdict.oneBank;
    }
    if (rich(b1) || rich(b2)) return TrimVerdict.rich;
    if (!lean(b1) && !lean(b2)) return TrimVerdict.normal;
    // Lean at idle: does it hold at higher revs?
    if (raised == null || raised.isEmpty) return TrimVerdict.leanOverall;
    return lean(raised.bank1) || lean(raised.bank2)
        ? TrimVerdict.leanOverall
        : TrimVerdict.vacuumLeak;
  }

  /// Which bank is off for [TrimVerdict.oneBank] (1 or 2).
  static int? offBank(TrimReading idle) {
    bool off(double? v) => v != null && v.abs() > limit;
    if (off(idle.bank1) && !off(idle.bank2)) return 1;
    if (off(idle.bank2) && !off(idle.bank1)) return 2;
    return null;
  }
}
