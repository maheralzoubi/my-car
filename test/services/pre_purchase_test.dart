import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/engine_checks.dart';
import 'package:mycar/core/services/obd_adapter.dart';
import 'package:mycar/core/services/obd_modules.dart';
import 'package:mycar/core/services/pre_purchase.dart';

PrePurchaseReport _r({
  List<String> codes = const [],
  List<ModuleScanResult> modules = const [],
  ReadinessResult? readiness,
  ClearInfo clear = const ClearInfo(distanceKm: 5000, warmUps: 200),
  Map<int, MisfireCount> misfires = const {},
  double? volts = 12.6,
}) =>
    PrePurchaseReport(
      checkedAt: DateTime(2026, 12, 16),
      engineCodes: codes,
      modules: modules,
      readiness: readiness,
      clearInfo: clear,
      misfires: misfires,
      batteryVolts: volts,
    );

List<String> _keys(PrePurchaseReport r) => [for (final f in r.findings) f.key];

void main() {
  test('a clean car: one OK finding', () {
    final r = _r();
    expect(_keys(r), ['pp_f_ok']);
    expect(r.level, PpLevel.ok);
  });

  test('codes cleared just before the sale is serious', () {
    final r = _r(clear: const ClearInfo(distanceKm: 8, warmUps: 2));
    expect(_keys(r), ['pp_f_cleared']);
    expect(r.level, PpLevel.crit);
    expect(r.findings.first.params, {'km': '8', 'n': '2'});
  });

  test('confirmed and pending codes are told apart', () {
    final r = _r(codes: ['P0420', '~P0171']);
    expect(r.confirmedCodes, ['P0420']);
    expect(r.pendingCodes, ['P0171']);
    expect(_keys(r), ['pp_f_codes', 'pp_f_pending']);
  });

  test('airbag module codes are serious, ABS ones a warning', () {
    final r = _r(modules: const [
      ModuleScanResult(VehicleModule.abs, ModuleScanStatus.read, ['480A12']),
      ModuleScanResult(VehicleModule.airbag, ModuleScanStatus.read, ['930A12']),
      ModuleScanResult(VehicleModule.steering, ModuleScanStatus.noReply),
    ]);
    expect(r.findings.first.params['module'], 'airbag');
    expect(r.findings.first.level, PpLevel.crit);
    expect(r.findings.last.params['module'], 'abs');
    expect(r.findings.last.level, PpLevel.warn);
    expect(r.modulesWithCodes, hasLength(2));
  });

  test('misfires, a lamp, a weak battery, unready self-tests', () {
    final r = _r(
      misfires: const {3: MisfireCount(recent: 4)},
      volts: 11.6,
      readiness: const ReadinessResult(
        milOn: false,
        dtcCount: 0,
        monitors: [
          ReadinessMonitor(name: 'Catalyst', status: MonitorStatus.notReady),
          ReadinessMonitor(name: 'Evap System', status: MonitorStatus.notReady),
        ],
      ),
    );
    expect(_keys(r), unorderedEquals(
        ['pp_f_misfire', 'pp_f_battery', 'pp_f_not_ready']));
    expect(r.level, PpLevel.warn);
  });

  test('a recent clear is not reported twice as unready self-tests', () {
    final r = _r(
      clear: const ClearInfo(distanceKm: 3),
      readiness: const ReadinessResult(
        milOn: false,
        dtcCount: 0,
        monitors: [
          ReadinessMonitor(name: 'Catalyst', status: MonitorStatus.notReady),
          ReadinessMonitor(name: 'Evap System', status: MonitorStatus.notReady),
        ],
      ),
    );
    expect(_keys(r), ['pp_f_cleared']);
  });

  test('most serious first', () {
    final r = _r(
      codes: ['~P0171', 'P0300'],
      readiness: const ReadinessResult(milOn: true, dtcCount: 1, monitors: []),
    );
    expect(r.findings.map((f) => f.level),
        [PpLevel.crit, PpLevel.crit, PpLevel.warn]);
  });

  test('text fills placeholders and localizes the module', () {
    const f = PpFinding(PpLevel.warn, 'pp_f_module',
        {'module': 'abs', 'codes': '480A12'});
    expect(
      f.text((k) => {
            'pp_f_module': '{module}: {codes}',
            'pp_module_abs': 'ABS',
          }[k]!),
      'ABS: 480A12',
    );
  });
}
