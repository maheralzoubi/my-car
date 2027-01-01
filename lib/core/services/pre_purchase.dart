import 'battery_test.dart';
import 'engine_checks.dart';
import 'inspection_readiness.dart';
import 'obd_adapter.dart' show ReadinessResult;
import 'obd_modules.dart';

/// Everything a pre-purchase check read from the car, and what it means
/// for someone about to buy it ([findings]). Read-only throughout.
class PrePurchaseReport {
  const PrePurchaseReport({
    required this.checkedAt,
    this.vin,
    this.makerId,
    this.engineCodes = const [],
    this.codesUnread = false,
    this.modules = const [],
    this.readiness,
    this.clearInfo = const ClearInfo(),
    this.misfires = const {},
    this.batteryVolts,
  });

  final DateTime checkedAt;
  final String? vin;

  /// `VehicleProfile.id`, when the maker is known.
  final String? makerId;

  /// Standard scan, pending ones with a leading '~'.
  final List<String> engineCodes;

  /// The standard scan got no answer at all: [engineCodes] being empty says
  /// nothing about the car.
  final bool codesUnread;

  /// Modules read on their own address (empty when the maker has no
  /// profile).
  final List<ModuleScanResult> modules;

  final ReadinessResult? readiness;
  final ClearInfo clearInfo;
  final Map<int, MisfireCount> misfires;

  /// One reading with the engine off (or as found).
  final double? batteryVolts;

  List<String> get confirmedCodes =>
      [for (final c in engineCodes) if (!c.startsWith('~')) c];

  List<String> get pendingCodes =>
      [for (final c in engineCodes) if (c.startsWith('~')) c.substring(1)];

  /// Modules that were read and hold codes.
  List<ModuleScanResult> get modulesWithCodes =>
      [for (final m in modules) if (m.wasRead && m.dtcs.isNotEmpty) m];

  /// Most serious first; a single [PpLevel.ok] finding when nothing is
  /// wrong.
  List<PpFinding> get findings {
    final out = <PpFinding>[];
    if (codesUnread) out.add(const PpFinding(PpLevel.warn, 'pp_f_unread'));
    if (clearInfo.recentlyCleared) {
      out.add(PpFinding(PpLevel.crit, 'pp_f_cleared', {
        'km': '${clearInfo.distanceKm ?? '—'}',
        'n': '${clearInfo.warmUps ?? '—'}',
      }));
    }
    if (readiness?.milOn ?? false) {
      out.add(const PpFinding(PpLevel.crit, 'pp_f_mil'));
    }
    if (confirmedCodes.isNotEmpty) {
      out.add(PpFinding(PpLevel.crit, 'pp_f_codes', {
        'codes': confirmedCodes.join(', '),
      }));
    }
    for (final m in modulesWithCodes) {
      out.add(PpFinding(
        m.module == VehicleModule.airbag ||
                m.module == VehicleModule.crashSensor
            ? PpLevel.crit
            : PpLevel.warn,
        'pp_f_module',
        {'module': m.module.name, 'codes': m.dtcs.join(', ')},
      ));
    }
    if (pendingCodes.isNotEmpty) {
      out.add(PpFinding(PpLevel.warn, 'pp_f_pending', {
        'codes': pendingCodes.join(', '),
      }));
    }
    final worst = MisfireCheck.worstCylinder(misfires);
    if (worst != null) {
      out.add(PpFinding(
        MisfireCheck.level(misfires[worst]!) == MisfireLevel.many
            ? PpLevel.crit
            : PpLevel.warn,
        'pp_f_misfire',
        {'n': '$worst'},
      ));
    }
    final r = readiness;
    if (r != null &&
        !r.milOn &&
        !clearInfo.recentlyCleared &&
        InspectionReadiness.of(r).verdict == InspectionVerdict.notReady) {
      // Not ready without a recent clear: the battery may have been off.
      out.add(const PpFinding(PpLevel.warn, 'pp_f_not_ready'));
    }
    final v = batteryVolts;
    if (v != null && BatteryTest.rest(v) == BatteryGrade.bad) {
      out.add(PpFinding(PpLevel.warn, 'pp_f_battery', {
        'v': v.toStringAsFixed(1),
      }));
    }
    if (out.isEmpty) out.add(const PpFinding(PpLevel.ok, 'pp_f_ok'));
    out.sort((a, b) => b.level.index.compareTo(a.level.index));
    return out;
  }

  /// The overall result: the most serious finding's level.
  PpLevel get level => findings.first.level;
}

enum PpLevel { ok, warn, crit }

/// One line of the verdict: a localization key and its `{placeholders}`.
class PpFinding {
  const PpFinding(this.level, this.key, [this.params = const {}]);

  final PpLevel level;
  final String key;
  final Map<String, String> params;

  /// The localized text; a `{module}` value is localized as
  /// `pp_module_<name>`.
  ///
  /// [value] wraps every other value (codes, numbers) — e.g. in a
  /// left-to-right embedding inside Arabic text.
  String text(String Function(String) tr, {String Function(String)? value}) {
    var s = tr(key);
    params.forEach((k, v) {
      s = s.replaceAll(
        '{$k}',
        k == 'module' ? tr('pp_module_$v') : (value?.call(v) ?? v),
      );
    });
    return s;
  }
}
