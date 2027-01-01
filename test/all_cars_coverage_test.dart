// Cars beyond the one this app was built on: every maker's VIN reaches its
// profile, a car that ignores standard OBD-II still connects, and a maker
// with no published addresses is learned from the car itself.

import 'package:flutter_test/flutter_test.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/core/services/pre_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/elm327_sim.dart';
import 'helpers/fake_obd_adapter.dart';

OBDLiveData _poll(Rig rig) {
  OBDLiveData? last;
  final sub = rig.adapter.liveDataStream.listen((d) => last = d);
  rig.adapter.startLiveData();
  rig.async.elapse(const Duration(seconds: 25));
  rig.adapter.stopLiveData();
  rig.async.elapse(const Duration(seconds: 5));
  sub.cancel();
  return last!;
}

void main() {
  group('VIN → maker', () {
    const cars = {
      '4T1': 'toyota', 'JTF': 'toyota', '5TD': 'toyota', 'AHT': 'toyota',
      '2T2': 'toyota', '58A': 'toyota', //
      '5N1': 'nissan', '3N1': 'nissan', 'JNK': 'nissan', 'MDH': 'nissan',
      '5J6': 'honda', '19X': 'honda', 'JH4': 'honda',
      '3KP': 'hyundai_kia', '5XY': 'hyundai_kia', 'KNE': 'hyundai_kia',
      'KMT': 'hyundai_kia', 'KMF': 'hyundai_kia',
      '3MW': 'bmw', '5YM': 'bmw', 'WBX': 'bmw', 'LBV': 'bmw', 'WMZ': 'bmw',
      '2FA': 'ford', '1ZV': 'ford', 'MNC': 'ford', '5LT': 'ford',
      'TRU': 'vag', '3VV': 'vag', 'LFV': 'vag',
      'MMC': 'mitsubishi', 'ML3': 'mitsubishi', 'JM6': 'mazda',
      'MZ7': 'mg', 'MML': 'mg',
      '1C4': 'chrysler', '1C6': 'chrysler', '2C3': 'chrysler',
      '1J4': 'chrysler', 'JF1': 'subaru', '4S4': 'subaru',
    };
    for (final e in cars.entries) {
      test('${e.key} → ${e.value}', () {
        expect(VehicleProfile.forVin('${e.key}AA1AB1NA000001')?.id, e.value);
      });
    }

    test('GM plants are recognised as GM', () {
      for (final w in ['2G1', '3G1', '3GK', '2G6', 'KL8', 'LSG', '6G1']) {
        expect(VehicleProfile.isGmVin('${w}AA1AB1NA000001'), isTrue,
            reason: w);
      }
    });
  });

  test('every profile address is unique within its maker', () {
    for (final p in VehicleProfile.all) {
      final seen = <(int, int?)>{};
      for (final a in p.modules.values) {
        expect(seen.add((a.request, a.extendedAddress)), isTrue, reason: p.id);
      }
    }
  });

  test('Dodge: modules answer on request - 0x280, long lists included', () {
    const car = SimCar(
      protocol: '6',
      responses: {'0100': '41 00 BE 3E B8 11'},
      modules: {
        '747': SimModule('4C7', {
          '19020D': '00B\n0: 59 02 FF 40 35 00\n1: 08 41 21 00 04 00 00',
        }),
        '744': SimModule('4C4', {'19020D': '59 02 FF'}),
      },
    );
    sim(car, (rig) {
      final r = {
        for (final m in rig.drive(
          rig.adapter.scanModules(VehicleProfile.chrysler),
        ))
          m.module: m,
      };
      expect(r[VehicleModule.abs]!.dtcs, ['C0035', '~C0121']);
      expect(r[VehicleModule.airbag]!.wasRead, isTrue);
      expect(r[VehicleModule.airbag]!.dtcs, isEmpty);
      expect(r[VehicleModule.steering]!.status, ModuleScanStatus.noReply);
    });
  });

  group('car that refuses mode 01', () {
    test('OBDonUDS: connects, live values, faults, clear', () {
      const car = SimCar(
        protocol: '6',
        responses: {
          '0100': '7F 01 11',
          // 04 05 0C 0D supported, nothing above 0x20.
          '22F400': '62 F4 00 18 18 00 00',
          '22F404': '62 F4 04 80',
          '22F405': '62 F4 05 7B',
          '22F40C': '62 F4 0C 1A F8',
          '22F40D': '62 F4 0D 32',
          '14FFFF33': '54',
        },
        modules: {
          '7E0': SimModule('7E8', {
            '19020D': '59 02 FF 03 01 00 08',
            '22F190':
                '014\n0: 62 F1 90 34 54 31\n1: 42 31 31 48 4B 35 4A'
                '\n2: 55 31 32 33 34 35 36',
          }),
        },
        adapterVoltage: '14.1V',
      );
      sim(car, (rig) {
        expect(rig.adapter.isConnected, isTrue);
        expect(rig.adapter.sharesStandardObd, isTrue);
        final d = _poll(rig);
        expect(d.rpm, 1726);
        expect(d.coolantTempC, 83);
        expect(d.speedKmh, 50);
        expect(d.isUnsupported(OBDReading.throttle), isTrue);
        expect(rig.drive(rig.adapter.getDtcs()), ['P0301']);
        expect(rig.drive(rig.adapter.clearDtcs()), isTrue);
        expect(rig.elm.commands, isNot(contains('03')));
      });
    });

    const evModules = {
      '7E4': SimModule('7EC', {
        '3E00': '7E 00',
        '19020D': '59 02 FF 1A 2B 00 08',
      }),
    };

    test('EV with only its own modules: connects without live data', () {
      const ev = SimCar(
        protocol: '6',
        responses: {},
        adapterVoltage: '13.9V',
        modules: evModules,
      );
      sim(ev, (rig) {
        expect(rig.adapter.isConnected, isTrue);
        expect(rig.adapter.sharesStandardObd, isFalse);
        final d = _poll(rig);
        expect(d.rpm, isNull);
        expect(d.isUnsupported(OBDReading.rpm), isTrue);
        expect(d.batteryVoltage, 13.9);
        expect(rig.drive(rig.adapter.getDtcs()), ['P1A2B']);
      });
    });

    test('EV module that will not give its faults: an error, never []', () {
      const ev = SimCar(
        protocol: '6',
        adapterVoltage: '13.9V',
        modules: {
          '7E4': SimModule('7EC', {'3E00': '7E 00', '19020D': '7F 19 33'}),
        },
      );
      sim(ev, (rig) {
        expect(() => rig.drive(rig.adapter.getDtcs()), throwsStateError);
      });
    });

    test('one clean computer does not speak for one that refuses', () {
      SimCar ev(String first) => SimCar(
        protocol: '6',
        adapterVoltage: '13.9V',
        modules: {
          '7E2': SimModule('7EA', {'3E00': '7E 00', '19020D': first}),
          '7E4': const SimModule('7EC', {
            '3E00': '7E 00',
            '19020D': '7F 19 33',
          }),
        },
      );
      sim(ev('59 02 FF'), (rig) {
        expect(() => rig.drive(rig.adapter.getDtcs()), throwsStateError);
      });
      // Faults that were read are still shown.
      sim(ev('59 02 FF 1A 2B 00 08'), (rig) {
        expect(rig.drive(rig.adapter.getDtcs()), ['P1A2B']);
      });
    });

    test('a parked car whose gateway is awake is still "ignition off"', () {
      // No NO DATA in the auto search, battery at rest: not probed at all.
      const parked = SimCar(adapterVoltage: '12.3V', modules: evModules);
      sim(parked, connect: false, (rig) {
        expect(
          rig.connect,
          throwsA(
            isA<OBDConnectException>().having(
              (e) => e.reason,
              'reason',
              OBDFailureReason.ecuNotResponding,
            ),
          ),
        );
        expect(rig.elm.commands, isNot(contains('3E00')));
      });
    });
  });

  test('newer PIDs stand in for missing ones', () {
    const car = SimCar(
      protocol: '6',
      responses: {
        // 0C and 20 only; no 05, 0B, 0F, 11.
        '0100': '41 00 00 10 00 01',
        '0120': '41 20 00 00 00 01',
        '0140': '41 40 02 00 00 01', // 47, 60
        '0160': '41 60 03 00 00 01', // 67, 68, 80
        '0180': '41 80 02 00 00 00', // 87
        '010C': '41 0C 0B B8',
        '0147': '41 47 80',
        '0167': '41 67 01 7B 00',
        '0168': '41 68 01 46 00 00 00 00 00',
        '0187': '41 87 01 0C 80 00 00',
      },
    );
    sim(car, (rig) {
      final d = _poll(rig);
      expect(d.coolantTempC, 83);
      expect(d.intakeAirTempC, 30);
      expect(d.mapKpa, 100);
      expect(d.throttlePct, closeTo(50.2, 0.1));
      expect(d.isUnsupported(OBDReading.coolantTemp), isFalse);
    });
  });

  test('an ordinary car is not asked for the higher PID ranges', () {
    const car = SimCar(
      protocol: '6',
      responses: {
        '0100': '41 00 08 32 00 01',
        '0120': '41 20 00 00 00 01',
        '0140': '41 40 00 00 00 01',
        '0105': '41 05 7B',
      },
    );
    sim(car, (rig) {
      expect(_poll(rig).coolantTempC, 83);
      expect(rig.elm.commands, isNot(contains('0160')));
    });
  });

  group('a maker nobody has published', () {
    test('sweep reads each module\'s faults, whichever way it gives them', () {
      const car = SimCar(
        protocol: '6',
        responses: {'0100': '41 00 BE 3E B8 11'},
        modules: {
          '720': SimModule('728', {
            '3E00': '7E 00',
            '22F197': '62 F1 97 41 42 53',
            '19020D': '59 02 FF 40 35 00 08',
          }),
          '730': SimModule('738', {
            '3E00': '7E 00',
            '22F197': '62 F1 97 53 52 53',
            '19020D': '7F 19 11',
            '1380': '53 01 90 12',
          }),
          '740': SimModule('748', {
            '3E00': '7E 00',
            '19020D': '7F 19 11',
            '1380': '7F 13 11',
            '1800FF00': '58 01 91 23 E0',
          }),
          '750': SimModule('758', {'3E00': '7E 00', '19020D': '7F 19 33'}),
        },
      );
      sim(car, (rig) {
        final found = {
          for (final m in rig.drive(
            rig.adapter.discoverModules(),
            max: const Duration(minutes: 5),
          ))
            m.requestHex: m,
        };
        expect(found['720']!.faults, ['C0035']);
        expect(found['730']!.faults, ['B1012']);
        expect(found['740']!.faults, ['B1123']);
        expect(found['750']!.faults, isNull, reason: 'refused is unknown');

        final p = VehicleProfile.learned(found.values)!;
        expect(p.modules.keys, {VehicleModule.abs, VehicleModule.airbag});
        final scan = rig.drive(rig.adapter.scanModules(p));
        expect(scan.map((r) => r.dtcs), [
          ['C0035'],
          ['B1012'],
        ]);
      });
    });

    test('names are matched as whole words', () {
      VehicleModule? of(String n) => DiscoveredModule(
        request: 0x700,
        response: 0x708,
        reply: '7E00',
        systemName: n,
      ).module;
      expect(of('ABS/ESP 9.3'), VehicleModule.abs);
      expect(of('SRS_ECU'), VehicleModule.airbag);
      expect(of('EPS'), VehicleModule.steering);
      expect(of('STEPS'), isNull);
      expect(of('CABSTAT'), isNull);
    });

    test('learned modules are remembered for the model, not other cars',
        () async {
      SharedPreferences.setMockInitialValues({});
      const chery = 'LVVDB11B1NA000001', other = 'LS5A2ABE1NA000001';
      final fake = FakeOBDAdapter()
        ..vinToReturn = chery
        ..discoveryTotal = 1
        ..discoveredToReturn = const [
          DiscoveredModule(
            request: 0x720,
            response: 0x728,
            reply: '7E00',
            systemName: 'ABS',
          ),
        ];
      OBDService.setTestAdapter(fake);
      final obd = OBDService.instance;
      final device = FakeDevice(const []);
      await obd.initialize(device);
      await obd.getVin();
      expect(obd.profileFor(chery), isNull);
      await obd.discoverModules();
      expect(obd.profileFor(chery)!.modules.keys, [VehicleModule.abs]);

      await obd.initialize(device); // a new connection reads it back
      await obd.getVin();
      final saved = obd.profileFor(chery)!;
      expect(saved.modules[VehicleModule.abs]!.request, 0x720);
      expect(obd.profileFor(other), isNull);
    });
  });

  test('unread faults are never reported as a clean car', () async {
    final fake = FakeOBDAdapter()..dtcsUnreadable = true;
    OBDService.setTestAdapter(fake);
    final obd = OBDService.instance;
    await obd.initialize(FakeDevice(const []));
    expect(await obd.getDtcs(), isEmpty);
    expect(obd.dtcsUnread, isTrue);
    fake.dtcsUnreadable = false;
    await obd.getDtcs();
    expect(obd.dtcsUnread, isFalse);

    final report = PrePurchaseReport(
      checkedAt: DateTime(2026),
      codesUnread: true,
    );
    expect(report.findings.map((f) => f.key), ['pp_f_unread']);
  });
}
