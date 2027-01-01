import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/inspection_readiness.dart';
import 'package:mycar/core/services/obd_adapter.dart';

ReadinessMonitor _m(String name, MonitorStatus s) =>
    ReadinessMonitor(name: name, status: s);

ReadinessResult _r(List<ReadinessMonitor> monitors, {bool mil = false}) =>
    ReadinessResult(milOn: mil, dtcCount: mil ? 1 : 0, monitors: monitors);

const _ready = MonitorStatus.ready;
const _notReady = MonitorStatus.notReady;
const _na = MonitorStatus.notApplicable;

void main() {
  test('everything complete → ready', () {
    final r = InspectionReadiness.of(_r([
      _m('Misfire', _ready),
      _m('Catalyst', _ready),
      _m('Evap System', _ready),
      _m('Secondary Air', _na),
    ]));
    expect(r.verdict, InspectionVerdict.ready);
    expect(r.incomplete, isEmpty);
  });

  test('one incomplete monitor is still allowed', () {
    final r = InspectionReadiness.of(_r([
      _m('Catalyst', _ready),
      _m('Evap System', _notReady),
    ]));
    expect(r.verdict, InspectionVerdict.ready);
    expect(r.incomplete, ['Evap System']);
  });

  test('two incomplete monitors → not ready, names listed', () {
    final r = InspectionReadiness.of(_r([
      _m('Catalyst', _notReady),
      _m('Evap System', _notReady),
      _m('O2 Sensor', _ready),
    ]));
    expect(r.verdict, InspectionVerdict.notReady);
    expect(r.incomplete, ['Catalyst', 'Evap System']);
  });

  test('not-applicable monitors never count as incomplete', () {
    final r = InspectionReadiness.of(_r([
      _m('Catalyst', _ready),
      _m('Secondary Air', _na),
      _m('Heated Catalyst', _na),
    ]));
    expect(r.verdict, InspectionVerdict.ready);
  });

  test('the lamp on fails whatever the monitors say', () {
    final r = InspectionReadiness.of(_r([_m('Catalyst', _ready)], mil: true));
    expect(r.verdict, InspectionVerdict.milOn);
  });

  test('nothing to judge by → unknown', () {
    expect(InspectionReadiness.of(_r([])).verdict, InspectionVerdict.unknown);
    expect(
      InspectionReadiness.of(_r([_m('Catalyst', _na)])).verdict,
      InspectionVerdict.unknown,
    );
  });
}
