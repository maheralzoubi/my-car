// ProductionOBDAdapter.probeBmwModules against the simulated ELM327.

import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/obd_modules.dart';

import 'helpers/elm327_sim.dart';

void main() {
  test('reports which BMW addresses answer, and asks the gateway for its '
      'routing table', () {
    const car = SimCar(
      protocol: '6',
      responses: {'0100': '41 00 08 18 00 00'},
      modules: {
        // ACSM answers positively, DSC with a refusal: both are there.
        '6F1/01': SimModule('601', {'3E00': '7E 00'}),
        '6F1/29': SimModule('629', {'3E00': '7F 3E 11'}),
        // The gateway answers the probe and its routing-table read.
        '6F1/10': SimModule('610', {
          '3E00': '7E 00',
          '222509': '62 25 09 01 10 12 29',
        }),
      },
    );
    sim(car, (rig) {
      final probes = rig.drive(rig.adapter.probeBmwModules())!;
      expect(probes.map((p) => p.address), bmwDiagAddresses.keys);
      final present = {for (final p in probes) if (p.present) p.name};
      expect(present, {'ACSM', 'DSC', 'ZGW'});
      expect(
        probes.firstWhere((p) => p.name == 'EGS').present,
        isFalse,
      );
      expect(rig.elm.commands, contains('222509'));
      // Everything put back for ordinary OBD afterwards.
      expect(rig.elm.extendedAddress, isNull);
      expect(rig.elm.headers, isFalse);
    });
  });

  test('null when not connected', () {
    sim(const SimCar(protocol: '6'), connect: false, (rig) {
      expect(rig.drive(rig.adapter.probeBmwModules()), isNull);
    });
  });
}
