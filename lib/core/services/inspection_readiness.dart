import 'obd_adapter.dart' show ReadinessResult, MonitorStatus;

/// Would the car pass an OBD emissions check right now?
enum InspectionVerdict {
  /// Lamp off and every monitor (or all but one) complete.
  ready,

  /// Lamp off, but more monitors are incomplete than a check allows —
  /// typical in the days after the codes were cleared or the battery
  /// was disconnected.
  notReady,

  /// The check-engine lamp is on: a check fails whatever the monitors say.
  milOn,

  /// The car reported no monitors to judge by.
  unknown,
}

/// The verdict on a [ReadinessResult], using the rule most OBD emissions
/// checks follow (US EPA I/M guidance for 2001+ cars): the check-engine
/// lamp must be off, and at most one readiness monitor may be incomplete.
/// Inspection centres set their own rules, so this is a strong hint, not
/// a promise — the screen says so.
class InspectionReadiness {
  const InspectionReadiness._(this.verdict, this.incomplete);

  /// Incomplete monitors a check tolerates.
  static const allowedIncomplete = 1;

  factory InspectionReadiness.of(ReadinessResult r) {
    final applicable =
        r.monitors.where((m) => m.status != MonitorStatus.notApplicable);
    final incomplete = [
      for (final m in applicable)
        if (m.status == MonitorStatus.notReady) m.name,
    ];
    final InspectionVerdict verdict;
    if (r.milOn) {
      verdict = InspectionVerdict.milOn;
    } else if (applicable.isEmpty) {
      verdict = InspectionVerdict.unknown;
    } else if (incomplete.length > allowedIncomplete) {
      verdict = InspectionVerdict.notReady;
    } else {
      verdict = InspectionVerdict.ready;
    }
    return InspectionReadiness._(verdict, incomplete);
  }

  final InspectionVerdict verdict;

  /// Names of the applicable monitors that have not completed (adapter
  /// names, English).
  final List<String> incomplete;
}
