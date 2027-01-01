// ProductionOBDAdapter.readBatteryVoltage, against the simulated ELM327.

import 'package:flutter_test/flutter_test.dart';

import 'helpers/elm327_sim.dart';

void main() {
  group('readBatteryVoltage', () {
    test('reads the adapter\'s own pin-16 voltage (ATRV)', () {
      const car = SimCar(
        protocol: '6',
        responses: {'0100': '41 00 00 00 00 00'},
        adapterVoltage: '12.6V',
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        expect(rig.drive(rig.adapter.readBatteryVoltage()), 12.6);
        expect(rig.commandsAfter(skip), ['ATRV']);
      });
    });

    test('falls back to the engine computer (PID 0142) without ATRV', () {
      const car = SimCar(
        protocol: '6',
        responses: {
          // 0x20 → 0120 exists, 0x40 → 0140 exists, 0x42 advertised.
          '0100': '41 00 00 00 00 01',
          '0120': '41 20 00 00 00 01',
          '0140': '41 40 40 00 00 00',
          '0142': '41 42 30 D4', // 12 500 mV
        },
        // adapterVoltage null → the adapter answers "?" to ATRV.
      );
      sim(car, (rig) {
        expect(rig.drive(rig.adapter.readBatteryVoltage()), 12.5);
      });
    });

    test('null when neither answers', () {
      const car = SimCar(
        protocol: '6',
        responses: {'0100': '41 00 00 00 00 00'},
      );
      sim(car, (rig) {
        expect(rig.drive(rig.adapter.readBatteryVoltage()), isNull);
      });
    });

    test('null when not connected', () {
      const car = SimCar(protocol: '6', adapterVoltage: '12.6V');
      sim(car, connect: false, (rig) {
        expect(rig.drive(rig.adapter.readBatteryVoltage()), isNull);
      });
    });
  });
}
