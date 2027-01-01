// Manufacturer-specific diagnostics: UDS parsing, maker profiles, and the
// adapter's per-module sessions against the simulated ELM327 — plus the
// "this car has no such reading" set of the live poll.

import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/obd_adapter.dart';
import 'package:mycar/core/services/obd_modules.dart';
import 'package:mycar/core/services/obd_service.dart' show OBDLog, OBDService;

import 'helpers/elm327_sim.dart';
import 'helpers/fake_obd_adapter.dart';

const _noCodes = {'03': '43 00', '07': '47 00'};

/// Toyota on CAN 11/500 with an ABS module holding two faults (one
/// confirmed, one only pending), a clean airbag module, and no EPS module.
SimCar toyota({Map<String, SimModule>? modules}) => SimCar(
  protocol: '6',
  responses: {
    '0100': '41 00 08 18 00 00', // 05, 0C, 0D
    '010C': '41 0C 0B B8',
    '010D': '41 0D 00',
    '0105': '41 05 5A',
    ..._noCodes,
  },
  modules:
      modules ??
      const {
        // 59 02 FF + C0035-11 (2F: confirmed) + C1201-00 (04: pending).
        '7B0': SimModule('7B8', {
          '19020D': '00B\n0: 59 02 FF 40 35 11\n1: 2F 52 01 00 04 00 00',
        }),
        '780': SimModule('788', {'19020D': '59 02 FF'}),
      },
);

void main() {
  group('Uds', () {
    test('no stored faults → empty list', () {
      expect(Uds.parseDtcs('5902FF'), isEmpty);
    });

    test('confirmed and pending records; P / C / B / U letters', () {
      expect(
        Uds.parseDtcs(
          '5902FF'
          '4035112F'
          '90010004'
          '01710008'
          'C1000001',
        ),
        ['C0035', '~B1001', 'P0171', '~U0100'],
      );
    });

    test('records differing only in the failure-type byte are one code, '
        'confirmed if any of them is', () {
      expect(
        Uds.parseDtcs(
          '5902FF'
          '40351104'
          '40351308',
        ),
        ['C0035'],
      );
    });

    test(
      'zero padding is not a code; other payloads are not this response',
      () {
        expect(
          Uds.parseDtcs(
            '5902FF'
            '4035112F'
            '00000000',
          ),
          ['C0035'],
        );
        expect(Uds.parseDtcs('7F1911'), isNull);
        // First frame of a longer answer: not "no faults".
        expect(Uds.parseDtcs('5902FF480A12'), isNull);
        expect(Uds.parseDtcs('5902FF480A'), isNull);
        expect(Uds.parseDtcs('4300'), isNull);
      },
    );

    test('negative responses; "response pending" is not a refusal', () {
      expect(Uds.negativeCode('7F1911', 0x19), 0x11);
      expect(Uds.negativeCode('7F1978', 0x19), isNull);
      expect(Uds.negativeCode('7F2231', 0x19), isNull);
      expect(Uds.negativeCode('5902FF', 0x19), isNull);
    });

    test('ReadDataByIdentifier request and data', () {
      expect(Uds.readDidRequest(Uds.didVin), '22F190');
      expect(Uds.didData('62F1904A54', 0xF190), [0x4A, 0x54]);
      expect(Uds.didData('62F18C4A54', 0xF190), isNull);
      expect(Uds.didData('7F2231', 0xF190), isNull);
    });
  });

  group('VehicleProfile.forVin', () {
    test('picks the maker from the VIN', () {
      expect(VehicleProfile.forVin('JTDKN3DU0A0123456'), VehicleProfile.toyota);
      expect(VehicleProfile.forVin('JTHBK1GG0D2000001'), VehicleProfile.toyota);
      expect(
        VehicleProfile.forVin('KMHD84LF0HU000001'),
        VehicleProfile.hyundaiKia,
      );
      expect(
        VehicleProfile.forVin('KNAFK4A60E5000001'),
        VehicleProfile.hyundaiKia,
      );
      expect(VehicleProfile.forVin('1FAHP2F80GG000001'), VehicleProfile.ford);
      expect(VehicleProfile.forVin('JN1AZ4EH0FM000001'), VehicleProfile.nissan);
      // 2014 640i Gran Coupé.
      expect(VehicleProfile.forVin('WBA6A0C50ED000001'), VehicleProfile.bmw);
    });

    test('no profile → null', () {
      expect(VehicleProfile.forVin(null), isNull);
      expect(VehicleProfile.forVin('JTDKN3DU0A01234'), isNull); // too short
      expect(VehicleProfile.forVin('LS5A3DKE0NA000001'), isNull); // Changan
    });

    test('every address is an 11-bit CAN ID, none of them an OBD-II one', () {
      for (final p in VehicleProfile.all) {
        for (final a in [
          ...p.modules.values,
          ...p.alternates.values.expand((l) => l),
        ]) {
          if (a.is29Bit) {
            // Honda: ISO 15765-4 normal fixed addressing, tester F1, never
            // the functional 18DB33F1 or the engine's own target.
            expect(a.request & 0xFFFF00FF, 0x18DA00F1, reason: p.id);
            expect(a.response & 0xFFFFFF00, 0x18DAF100, reason: p.id);
            expect(a.request >> 8 & 0xFF, a.response & 0xFF);
            expect(a.requestHex, hasLength(8));
            continue;
          }
          if (a.request >= 0x7E0 && a.request <= 0x7EF) {
            // Only the gearbox may sit in the OBD-II range, at the pair ISO
            // 15765-4 gives the second emission ECU — never the engine's.
            expect((a.request, a.response), (0x7E1, 0x7E9), reason: p.id);
            expect(p.modules[VehicleModule.transmission], a, reason: p.id);
            continue;
          }
          for (final id in [a.request, a.response]) {
            // Most makers keep diagnostics in 0x600–0x7FF; Mitsubishi's
            // newer modules answer as low as 0x484.
            expect(id, inInclusiveRange(0x400, 0x7FF), reason: p.id);
            expect(id == 0x7DF || (id >= 0x7E0 && id <= 0x7EF), isFalse);
          }
          expect(a.requestHex, hasLength(3));
          // Extended addressing always says which byte replies lead with:
          // BMW's modules answer with the tester's address, everyone
          // else's with their own. Normal addressing has neither.
          expect(a.replyAddress != null, a.extendedAddress != null);
          if (a.extendedAddress != null) {
            expect(
              a.replyAddress,
              p == VehicleProfile.bmw ? 0xF1 : a.extendedAddress,
              reason: p.id,
            );
          }
        }
      }
    });
  });

  // Every module session holds the ELM's own receive timer open and hands
  // it back, around whatever it came to ask.
  const held = ['ATAL', 'ATAT0', 'ATSTFF'];
  const released = ['ATAT1', 'ATST00'];

  group('scanModules', () {
    test(
      'asks each module on its own address, then restores OBD addressing',
      () {
        sim(toyota(), (rig) {
          final skip = rig.elm.commands.length;
          final results = rig.drive(
            rig.adapter.scanModules(VehicleProfile.toyota),
          );

          expect(rig.commandsAfter(skip), [
            ...held,
            'ATSH7B0', 'ATCRA7B8', '19020D',
            'ATSH780', 'ATCRA788', '19020D',
            'ATSH7A1', 'ATCRA7A9', '19020D',
            'ATSH7C0', 'ATCRA7C8', '19020D',
            // The body module is behind the 0x750 gateway, so it needs the
            // extended-addressing setup the others do not.
            'ATSH750', 'ATCRA758', 'ATCEA40',
            'ATFCSH750', 'ATFCSD40300000', 'ATFCSM1', 'ATH1', '19020D',
            // The gearbox is normally addressed again: all that is undone.
            'ATSH7E1', 'ATCRA7E9', 'ATH0', 'ATCEA', 'ATFCSM0', '19020D',
            'ATH0', 'ATFCSM0', 'ATCEA', 'ATAR', 'ATSH7DF',
            ...released,
          ]);
          expect(results.map((r) => r.module), [
            VehicleModule.abs,
            VehicleModule.airbag,
            VehicleModule.steering,
            VehicleModule.cluster,
            VehicleModule.body,
            VehicleModule.transmission,
          ]);
          expect(results[0].status, ModuleScanStatus.read);
          expect(results[0].dtcs, ['C0035', '~C1201']);
          expect(results[1].status, ModuleScanStatus.read);
          expect(results[1].dtcs, isEmpty);
          expect(results[2].status, ModuleScanStatus.noReply);
          expect(results[2].wasRead, isFalse);

          // The exchange is kept apart from the ring buffer polling fills.
          final raw = OBDLog.instance.pinned['Module session (raw)']!.join(
            '\n',
          );
          expect(raw, contains('TX ATSH7B0'));
          expect(raw, contains('TX ATSH7DF'));
          expect(
            OBDLog.instance.dump(),
            contains('== Module session (raw) =='),
          );

          // The standard scan still reaches the engine ECU afterwards.
          expect(rig.elm.header, '7DF');
          expect(rig.elm.receiveFilter, isNull);
          expect(rig.drive(rig.adapter.getDtcs()), isEmpty);
          rig.adapter.startLiveData();
          OBDLiveData? frame;
          final sub = rig.adapter.liveDataStream.listen((d) => frame = d);
          rig.async.elapse(const Duration(seconds: 5));
          expect(frame?.rpm, 750);
          rig.adapter.stopLiveData();
          rig.async.elapse(const Duration(seconds: 5));
          sub.cancel();
        });
      },
    );

    test('BMW F-series (2014 640i): extended addressing through 6F1, BMW '
        'fault numbers, everything undone afterwards', () {
      final car = SimCar(
        protocol: '6',
        responses: const {
          '0100': '41 00 08 18 00 00',
          '010C': '41 0C 0B B8',
          ..._noCodes,
        },
        modules: const {
          // DSC: 480A12 confirmed + D35BFF pending (multi-frame).
          '6F1/29': SimModule('629', {
            '19020D': '59 02 FF 48 0A 12 2F D3 5B FF 04',
          }),
          // ACSM: clean.
          '6F1/01': SimModule('601', {'19020D': '59 02 FF'}),
          // KOMBI answers, EPS (30) is absent.
          '6F1/60': SimModule('660', {'19020D': '7F 19 31'}),
          // EGS (gearbox): one confirmed fault of its own.
          '6F1/18': SimModule('618', {'19020D': '59 02 FF 42 01 04 08'}),
          // ICM (central crash sensor): an airbag-lamp fault kept here.
          '6F1/1C': SimModule('61C', {'19020D': '59 02 FF 93 1C 20 08'}),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final results = rig.drive(rig.adapter.scanModules(VehicleProfile.bmw));

        List<String> setup(String ecu, [String request = '19020D']) => [
          'ATSH6F1',
          'ATCRA6$ecu',
          'ATCEA$ecu',
          'ATFCSH6F1',
          'ATFCSD${ecu}300000',
          'ATFCSM1',
          'ATH1',
          request,
        ];
        expect(rig.commandsAfter(skip), [
          ...held,
          ...setup('29'), ...setup('01'), ...setup('30'), ...setup('60'),
          // KOMBI refused 0x19: it is asked once more in an extended
          // session, which it does not grant either.
          ...setup('60', '1003'),
          ...setup('40'), ...setup('18'), ...setup('1C'),
          'ATH0', 'ATFCSM0', 'ATCEA', 'ATAR', 'ATSH7DF',
          ...released,
        ]);

        final byModule = {for (final r in results) r.module: r};
        expect(byModule[VehicleModule.abs]!.dtcs, ['480A12', '~D35BFF']);
        expect(byModule[VehicleModule.airbag]!.status, ModuleScanStatus.read);
        expect(byModule[VehicleModule.airbag]!.dtcs, isEmpty);
        expect(
          byModule[VehicleModule.steering]!.status,
          ModuleScanStatus.noReply,
        );
        expect(
          byModule[VehicleModule.cluster]!.status,
          ModuleScanStatus.refused,
        );
        // The gearbox's own fault, which a standard scan never shows.
        expect(
          byModule[VehicleModule.transmission]!.status,
          ModuleScanStatus.read,
        );
        expect(byModule[VehicleModule.transmission]!.dtcs, ['420104']);
        expect(byModule[VehicleModule.crashSensor]!.dtcs, ['931C20']);

        expect(rig.elm.extendedAddress, isNull);
        expect(rig.elm.fcUser, isFalse);
        expect(rig.elm.headers, isFalse);
        expect(rig.drive(rig.adapter.getDtcs()), isEmpty);
      });
    });

    test('a module that refuses 0x19 in the default session is read again '
        'inside an extended one, then handed back to the default', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          // ACSM (airbag): locked in the default session — exactly what a
          // real BMW does while DSC answers straight away.
          '6F1/01': SimModule(
            '601',
            {
              '19020D': '7F 19 7F', // serviceNotSupportedInActiveSession
              '1003': '50 03 00 32 01 F4',
              '1001': '50 01',
            },
            inExtendedSession: {'19020D': '59 02 FF 93 0A 12 08'},
          ),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final results = rig.drive(rig.adapter.scanModules(VehicleProfile.bmw));
        final airbag = results.firstWhere(
          (r) => r.module == VehicleModule.airbag,
        );
        expect(airbag.status, ModuleScanStatus.read);
        expect(airbag.dtcs, ['930A12']);
        // DSC (29) is absent here, then ACSM (01) is asked, escalated,
        // re-asked and closed again, then EPS (30), KOMBI (60), CAS (40),
        // EGS (18) and ICM (1C).
        expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
          '19020D', // DSC 29
          '19020D', '1003', '19020D', '1001', // ACSM 01
          '19020D', '19020D', '19020D', '19020D', '19020D', // EPS…ICM
        ]);
      });
    });

    test('a module still refusing inside an extended session stays '
        '"refused", never fault-free', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          '6F1/01': SimModule('601', {
            '19020D': '7F 19 33', // securityAccessDenied, in both sessions
            '1003': '50 03 00 32 01 F4',
            '1001': '50 01',
          }),
        },
      );
      sim(car, (rig) {
        final results = rig.drive(rig.adapter.scanModules(VehicleProfile.bmw));
        final airbag = results.firstWhere(
          (r) => r.module == VehicleModule.airbag,
        );
        expect(airbag.status, ModuleScanStatus.refused);
        expect(airbag.dtcs, isEmpty);
      });
    });

    test('a module too slow for the ELM default timer is still read: the '
        'session holds the timer open, then gives it back', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          // ACSM behind the gateway: silent at the default ~200 ms.
          '6F1/01': SimModule('601', {
            '19020D': '59 02 FF 93 0A 12 08',
          }, needsLongTimeout: true),
        },
      );
      sim(car, (rig) {
        final results = rig.drive(rig.adapter.scanModules(VehicleProfile.bmw));
        final airbag = results.firstWhere(
          (r) => r.module == VehicleModule.airbag,
        );
        expect(airbag.status, ModuleScanStatus.read);
        expect(airbag.dtcs, ['930A12']);
        // Live polling must not inherit the slow timing.
        expect(rig.elm.adaptiveTiming, isTrue);
        expect(rig.elm.timeoutSetting, 0x32);
        expect(rig.elm.allowLong, isTrue);
      });
    });

    test('an unread module carries the address asked and the answer, so a '
        'wrong address is told apart from a refusal', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          // ACSM is there and refusing; DSC is not at this address at all.
          '6F1/01': SimModule('601', {'19020D': '7F 19 33'}),
        },
      );
      sim(car, (rig) {
        final results = rig.drive(rig.adapter.scanModules(VehicleProfile.bmw));
        final byModule = {for (final r in results) r.module: r};
        expect(
          byModule[VehicleModule.airbag]!.detail,
          '6F1/01 → 7F 19 33 securityAccessDenied',
        );
        expect(byModule[VehicleModule.abs]!.detail, '6F1/29 → no reply');
        // A module that was read has nothing to explain.
        expect(
          byModule[VehicleModule.airbag]!.status,
          ModuleScanStatus.refused,
        );
      });
    });

    test('a long answer cut off after its first frame is never "read, no '
        'faults" — normal and extended addressing', () {
      sim(toyota(), (rig) {
        rig.elm.losesConsecutiveFrames = true;
        final r = rig.drive(rig.adapter.scanModules(VehicleProfile.toyota));
        expect(r[0].module, VehicleModule.abs);
        expect(r[0].status, ModuleScanStatus.noReply);
        expect(r[0].wasRead, isFalse);
      });
      final bmw = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
        modules: const {
          '6F1/01': SimModule('601', {
            '19020D': '59 02 FF 93 0A 12 2F D3 5B FF 04',
          }),
        },
      );
      sim(bmw, (rig) {
        rig.elm.losesConsecutiveFrames = true;
        final r = rig.drive(rig.adapter.scanModules(VehicleProfile.bmw));
        final airbag = r.firstWhere((m) => m.module == VehicleModule.airbag);
        expect(airbag.status, ModuleScanStatus.noReply);
      });
    });

    test('a module that refuses service 19 is "refused", not fault-free', () {
      final car = toyota(
        modules: const {
          '7B0': SimModule('7B8', {'19020D': '7F 19 11'}),
        },
      );
      sim(car, (rig) {
        final results = rig.drive(
          rig.adapter.scanModules(VehicleProfile.toyota),
        );
        expect(results[0].status, ModuleScanStatus.refused);
        expect(results[0].wasRead, isFalse);
        expect(results[0].dtcs, isEmpty);
      });
    });

    test('clone without ATSH: nothing is reported and nothing is changed', () {
      sim(toyota(), supportsModuleAddressing: false, (rig) {
        final skip = rig.elm.commands.length;
        final results = rig.drive(
          rig.adapter.scanModules(VehicleProfile.toyota),
        );
        expect(results, isEmpty);
        expect(rig.commandsAfter(skip), [...held, 'ATSH7B0', ...released]);
        expect(rig.drive(rig.adapter.getDtcs()), isEmpty);
      });
    });

    test('K-line car (found by the auto search): no module addressing', () {
      final car = SimCar(
        protocol: '3',
        wrongProtocolReply: 'CAN ERROR',
        responses: const {'0100': '41 00 08 18 00 00'},
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final results = rig.drive(
          rig.adapter.scanModules(VehicleProfile.toyota),
        );
        expect(results, isEmpty);
        expect(rig.commandsAfter(skip), ['ATDPN']);
      });
    });

    test('live polling is held off for the whole module session', () {
      sim(toyota(), (rig) {
        rig.adapter.startLiveData();
        rig.async.elapse(const Duration(milliseconds: 2990));
        final skip = rig.elm.commands.length;
        final scan = rig.adapter.scanModules(VehicleProfile.toyota);
        rig.drive(scan);
        final cmds = rig.commandsAfter(skip);
        final first = cmds.indexOf('ATSH7B0');
        final last = cmds.indexOf('ATSH7DF');
        expect(first, isNot(-1));
        expect(
          cmds.sublist(first, last).where((c) => c.startsWith('01')),
          isEmpty,
          reason: 'no OBD PID may be sent to a module',
        );
        rig.adapter.stopLiveData();
        rig.async.elapse(const Duration(seconds: 5));
      });
    });

    test('not connected → empty, no commands', () {
      sim(toyota(), connect: false, (rig) {
        expect(
          rig.drive(rig.adapter.scanModules(VehicleProfile.toyota)),
          isEmpty,
        );
        expect(rig.elm.commands, isEmpty);
      });
    });
  });

  group('setCentralLocking', () {
    SimCar jbbf(Map<String, String> responses, {Map<String, String>? open}) =>
        SimCar(
          protocol: '6',
          responses: const {'0100': '41 00 08 18 00 00'},
          modules: {
            // JBBF on diagnostic address 0x00: answers on 600.
            '6F1/00': SimModule('600', responses, inExtendedSession: open),
          },
        );

    test('unlock writes 2E DA88 04 to the JBBF and reports done', () {
      sim(jbbf({'2EDA880004': '6E DA 88'}), (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.setCentralLocking(VehicleProfile.bmw, lock: false),
        );
        expect(r.status, CommandStatus.done);
        expect(r.ok, isTrue);
        expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
          '2EDA880004',
        ]);
        // Addressed as a BMW module, and put back afterwards.
        expect(rig.commandsAfter(skip), contains('ATCEA00'));
        expect(rig.elm.extendedAddress, isNull);
      });
    });

    test('lock writes the lock action instead', () {
      sim(jbbf({'2EDA880001': '6E DA 88'}), (rig) {
        final r = rig.drive(
          rig.adapter.setCentralLocking(VehicleProfile.bmw, lock: true),
        );
        expect(r.status, CommandStatus.done);
      });
    });

    test('a refusal in the default session is retried in an extended one', () {
      final car = jbbf(
        {
          '2EDA880004': '7F 2E 7F', // serviceNotSupportedInActiveSession
          '1003': '50 03 00 32 01 F4',
          '1001': '50 01',
        },
        open: {'2EDA880004': '6E DA 88'},
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.setCentralLocking(VehicleProfile.bmw, lock: false),
        );
        expect(r.status, CommandStatus.done);
        expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
          '2EDA880004',
          '1003',
          '2EDA880004',
          '1001',
        ]);
      });
    });

    test('a one-byte action refused with 7F 2E 13 is retried one byte '
        'narrower — the real F13 answer', () {
      final car = jbbf({
        // The car's own refusal: it wants the other width.
        '2EDA880004': '7F 2E 13',
        '2EDA8804': '6E DA 88',
      });
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.setCentralLocking(VehicleProfile.bmw, lock: false),
        );
        expect(r.status, CommandStatus.done);
        expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
          '2EDA880004',
          '2EDA8804',
        ]);
      });
    });

    test('a module that keeps refusing is reported, never as success', () {
      final car = jbbf({
        '2EDA880004': '7F 2E 33', // securityAccessDenied in both sessions
        '1003': '50 03 00 32 01 F4',
        '1001': '50 01',
      });
      sim(car, (rig) {
        final r = rig.drive(
          rig.adapter.setCentralLocking(VehicleProfile.bmw, lock: false),
        );
        expect(r.status, CommandStatus.refused);
        expect(r.ok, isFalse);
        expect(r.detail, '6F1/00 → 7F 2E 33 securityAccessDenied');
      });
    });

    test('a silent JBBF is "no reply", not a lock', () {
      sim(jbbf(const {}), (rig) {
        final r = rig.drive(
          rig.adapter.setCentralLocking(VehicleProfile.bmw, lock: true),
        );
        expect(r.status, CommandStatus.noReply);
        expect(r.detail, '6F1/00 → no reply');
      });
    });

    test(
      'a maker with no known command is "unsupported" and sends nothing',
      () {
        sim(toyota(), (rig) {
          final skip = rig.elm.commands.length;
          final r = rig.drive(
            rig.adapter.setCentralLocking(VehicleProfile.ford, lock: true),
          );
          expect(r.status, CommandStatus.unsupported);
          expect(rig.commandsAfter(skip), isEmpty);
        });
      },
    );

    group('Toyota body ECU', () {
      SimCar body(
        Map<String, String> responses, {
        String replyAddress = '40',
      }) => SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
        modules: {
          // Main Body ECU behind gateway 0x750 at extended address
          // 0x40; its replies lead with its own address, not F1.
          '750/40': SimModule('758', responses, replyAddress: replyAddress),
        },
      );

      test('lock sends KWP 30 11 00 80 00 to 750/40 and reports done', () {
        sim(body({'3011008000': '70 11'}), (rig) {
          final skip = rig.elm.commands.length;
          final r = rig.drive(
            rig.adapter.setCentralLocking(VehicleProfile.toyota, lock: true),
          );
          expect(r.status, CommandStatus.done);
          expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
            '3011008000',
          ]);
          expect(rig.commandsAfter(skip), containsAll(['ATSH750', 'ATCEA40']));
          expect(rig.elm.extendedAddress, isNull);
        });
      });

      test('unlock sends 30 11 00 40 00; a flat 70 00 counts as done', () {
        sim(body({'3011004000': '70 00'}), (rig) {
          final r = rig.drive(
            rig.adapter.setCentralLocking(VehicleProfile.toyota, lock: false),
          );
          expect(r.status, CommandStatus.done);
        });
      });

      test('a frame led by F1 is not this module\'s reply', () {
        sim(body({'3011008000': '70 11'}, replyAddress: 'F1'), (rig) {
          final r = rig.drive(
            rig.adapter.setCentralLocking(VehicleProfile.toyota, lock: true),
          );
          expect(r.status, CommandStatus.noReply);
          expect(r.detail, '750/40 → no reply');
        });
      });

      test('a refusal is reported with its code, never as a lock', () {
        sim(body({'3011008000': '7F 30 31'}), (rig) {
          final r = rig.drive(
            rig.adapter.setCentralLocking(VehicleProfile.toyota, lock: true),
          );
          expect(r.status, CommandStatus.refused);
          expect(r.detail, '750/40 → 7F 30 31 requestOutOfRange');
        });
      });
    });

    group('Hyundai / Kia IGMP', () {
      SimCar igmp(Map<String, String> responses, {Map<String, String>? open}) =>
          SimCar(
            protocol: '6',
            responses: const {'0100': '41 00 08 18 00 00'},
            modules: {
              '770': SimModule('778', responses, inExtendedSession: open),
            },
          );

      test('lock is 2F BC10 03 on 0x770, sent again inside 10 03 after a '
          'default-session refusal', () {
        final car = igmp(
          {
            '2FBC1003': '7F 2F 7F', // not in this session
            '1003': '50 03 00 32 01 F4',
            '1001': '50 01',
          },
          open: {'2FBC1003': '6F BC 10 03'},
        );
        sim(car, (rig) {
          final skip = rig.elm.commands.length;
          final r = rig.drive(
            rig.adapter.setCentralLocking(
              VehicleProfile.hyundaiKia,
              lock: true,
            ),
          );
          expect(r.status, CommandStatus.done);
          expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
            '2FBC1003',
            '1003',
            '2FBC1003',
            '1001',
          ]);
          expect(rig.commandsAfter(skip), contains('ATSH770'));
        });
      });

      test('unlock is 2F BC11 03; a bare 6F counts as done', () {
        sim(igmp({'2FBC1103': '6F'}), (rig) {
          final r = rig.drive(
            rig.adapter.setCentralLocking(
              VehicleProfile.hyundaiKia,
              lock: false,
            ),
          );
          expect(r.status, CommandStatus.done);
        });
      });

      test('a refusal in both sessions is reported, never as a lock', () {
        final car = igmp(
          {
            '2FBC1003': '7F 2F 22', // conditionsNotCorrect, e.g. not in Park
            '1003': '50 03 00 32 01 F4',
            '1001': '50 01',
          },
          open: {'2FBC1003': '7F 2F 22'},
        );
        sim(car, (rig) {
          final r = rig.drive(
            rig.adapter.setCentralLocking(
              VehicleProfile.hyundaiKia,
              lock: true,
            ),
          );
          expect(r.status, CommandStatus.refused);
          expect(r.detail, '770 → 7F 2F 22 conditionsNotCorrect');
        });
      });
    });

    test('only the BMW command is marked as verified on a real car', () {
      expect(VehicleProfile.bmw.centralLocking!.verified, isTrue);
      expect(VehicleProfile.toyota.centralLocking!.verified, isFalse);
      expect(VehicleProfile.hyundaiKia.centralLocking!.verified, isFalse);
      expect(VehicleProfile.ford.centralLocking, isNull);
    });

    test('a clone that cannot address modules is "unreachable"', () {
      sim(jbbf({'2EDA880004': '6E DA 88'}), supportsModuleAddressing: false, (
        rig,
      ) {
        final r = rig.drive(
          rig.adapter.setCentralLocking(VehicleProfile.bmw, lock: false),
        );
        expect(r.status, CommandStatus.unreachable);
        expect(r.ok, isFalse);
      });
    });
  });

  group('Mitsubishi', () {
    test('58 <count> + 3-byte records; status bit 6 = present now', () {
      expect(
        Uds.parseKwpStatusDtcs(
          '5802'
          '4241E0'
          '017120',
        ),
        ['C0241', '~P0171'],
      );
      expect(Uds.parseKwpStatusDtcs('5800'), isEmpty);
      // Promised two records, carried one: cut off, not "one fault".
      expect(
        Uds.parseKwpStatusDtcs(
          '5802'
          '4241E0',
        ),
        isNull,
      );
      expect(Uds.parseKwpStatusDtcs('5902FF'), isNull);
    });

    SimCar mitsu(Map<String, SimModule> modules) => SimCar(
      protocol: '6',
      responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
      modules: modules,
    );

    const session = {'1092': '50 92'};

    test('reads with 18 00 FF 00 inside 10 92, never 19, and a long answer '
        'off the +8 pairing completes because flow control is aimed at it', () {
      final car = mitsu(const {
        // ABS/ASC: two faults, a two-frame answer from 785.
        '784': SimModule('785', {
          ...session,
          '1800FF00': '008\n0: 58 02 42 41 E0 01\n1: 71 20',
        }),
        // Pajero Sport KS airbag at 6E0/51C: clean.
        '6E0': SimModule('51C', {...session, '1800FF00': '58 00'}),
        // A KH: nothing at 620, its ETACS at the older 7A0/7A1.
        '7A0': SimModule('7A1', {...session, '1800FF00': '58 00'}),
      });
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final results = rig.drive(
          rig.adapter.scanModules(VehicleProfile.mitsubishi),
        );
        final by = {for (final r in results) r.module: r};
        expect(by[VehicleModule.abs]!.dtcs, ['C0241', '~P0171']);
        expect(by[VehicleModule.airbag]!.status, ModuleScanStatus.read);
        expect(by[VehicleModule.body]!.status, ModuleScanStatus.read);
        expect(by[VehicleModule.cluster]!.status, ModuleScanStatus.noReply);
        expect(results, hasLength(5));

        final sent = rig.commandsAfter(skip);
        expect(sent.where((c) => c.startsWith('19')), isEmpty);
        expect(sent, containsAll(['ATFCSH784', 'ATFCSD300000', 'ATFCSM1']));
        // The older body address is asked only after the newer one.
        expect(sent.indexOf('ATSH7A0'), greaterThan(sent.indexOf('ATSH620')));
        // The airbag answered at its first address: no second try.
        expect(sent, isNot(contains('ATSH78C')));
        // Flow control handed back for live polling.
        expect(sent.last == 'ATFCSM0' || sent.contains('ATFCSM0'), isTrue);
      });
    });

    test('a refusal to 18 is reported with its own service', () {
      final car = mitsu(const {
        '784': SimModule('785', {...session, '1800FF00': '7F 18 22'}),
      });
      sim(car, (rig) {
        final results = rig.drive(
          rig.adapter.scanModules(VehicleProfile.mitsubishi),
        );
        final abs = results.firstWhere((r) => r.module == VehicleModule.abs);
        expect(abs.status, ModuleScanStatus.refused);
        expect(abs.detail, '784 → 7F 18 22 conditionsNotCorrect');
      });
    });

    test('clears with 14 FF 00, at the address the module answers on', () {
      final car = mitsu(const {
        '7A0': SimModule('7A1', {...session, '14FF00': '54 FF 00'}),
      });
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.clearModuleDtcs(
            VehicleProfile.mitsubishi,
            VehicleModule.body,
          ),
        );
        expect(r.status, CommandStatus.done);
        final sent = rig.commandsAfter(skip);
        expect(sent, isNot(contains('14FFFFFF')));
        expect(sent.where((c) => c == '14FF00'), hasLength(2)); // 620, 7A0
      });
    });
  });

  group('flow control off the +8 pairing', () {
    test('a module on the standard pairing is left to the ELM', () {
      sim(toyota(), (rig) {
        final skip = rig.elm.commands.length;
        rig.drive(rig.adapter.scanModules(VehicleProfile.toyota));
        final sent = rig.commandsAfter(skip);
        // 7B0/7B8 and 780/788: the ELM's own flow control already fits.
        expect(sent, isNot(contains('ATFCSH7B0')));
        expect(sent, isNot(contains('ATFCSH780')));
      });
    });

    test('Nissan\'s +0x20 pairing gets it too, so a long fault list from '
        'its body computer is not cut to one frame', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          '745': SimModule('765', {
            '10C0': '50 C0',
            '19020D': '00B\n0: 59 02 FF 90 01 00\n1: 2F 91 02 00 2F 00 00',
          }),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final results = rig.drive(
          rig.adapter.scanModules(VehicleProfile.nissan),
        );
        final body = results.firstWhere((r) => r.module == VehicleModule.body);
        expect(body.dtcs, ['B1001', 'B1102']);
        expect(rig.commandsAfter(skip), contains('ATFCSH745'));
      });
    });
  });

  group('inspectModule', () {
    SimCar car(Map<String, SimModule> modules) => SimCar(
      protocol: '6',
      responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
      modules: modules,
    );

    test('reads identity, faults with status, the parts it watches and the '
        'snapshot of each stored fault', () {
      final airbag = car(const {
        '7D2': SimModule('7DA', {
          '1902FF': '00B\n0: 59 02 FF 80 01 13\n1: 2F 80 02 11 50',
          '22F197': '62 F1 97 53 52 53',
          '22F187': '00E\n0: 62 F1 87 39 35 39\n1: 31 30 2D 46 32 30 30\n2: 30',
          '190A':
              '013\n0: 59 0A FF 80 01 13\n1: 2F 80 01 1A 00 80 02\n2: 13 00 80 10 11 40',
          '1904800113FF': '00A\n0: 59 04 80 01 13 2F\n1: 01 02 0C 80',
        }),
      });
      sim(airbag, (rig) {
        final r = rig.drive(
          rig.adapter.inspectModule(
            VehicleProfile.hyundaiKia,
            VehicleModule.airbag,
          ),
        )!;
        expect(r.address.requestHex, '7D2');
        expect(r.identity[0xF197], 'SRS');
        expect(r.identity[0xF187], '95910-F2000');
        // B0002 only "not tested yet" (0x50): listed as watched, not a fault.
        expect(r.faults.map((f) => f.code), ['B0001']);
        final f = r.faults.single;
        expect(f.activeNow, isTrue);
        expect(f.confirmed, isTrue);
        expect(f.failureType, 0x13);
        expect(r.monitored, hasLength(4));
        expect(r.components.keys, ['B0001', 'B0002', 'B0010']);
        expect(r.components['B0001'], hasLength(2));
        expect(r.snapshots['B0001'], startsWith('5904'));
        expect(r.faultsRefusal, isNull);
        expect(rig.elm.header, '7DF');
      });
    });

    test('a module that keeps everything behind the extended session gives '
        'the parts it watches and its snapshots there too, not "does not '
        'list them"', () {
      const refused = '7F 19 22'; // conditionsNotCorrect
      final airbag = car(const {
        '7D2': SimModule(
          '7DA',
          {
            '1902FF': refused,
            '190A': refused,
            '1904800113FF': refused,
            '1003': '50 03 00 32 01 F4',
            '22F187': '62 F1 87 41 42',
          },
          inExtendedSession: {
            '1902FF': '59 02 FF 80 01 13 2F',
            '190A': '00B\n0: 59 0A FF 80 01 13\n1: 2F 80 02 11 50',
            '1904800113FF': '00A\n0: 59 04 80 01 13 2F\n1: 01 02 0C 80',
          },
        ),
      });
      sim(airbag, (rig) {
        final r = rig.drive(
          rig.adapter.inspectModule(
            VehicleProfile.hyundaiKia,
            VehicleModule.airbag,
          ),
        )!;
        expect(r.faults.map((f) => f.code), ['B0001']);
        expect(r.monitored, hasLength(2));
        expect(r.monitoredRefusal, isNull);
        expect(r.snapshots['B0001'], startsWith('5904'));
        // Identity is still read in the default session.
        expect(r.identity[0xF187], 'AB');
        // Its raw capture is its own: a deep check never replaces the
        // scan's, or another module's.
        expect(
          OBDLog.instance.pinned['Module session (raw): airbag'],
          isNotNull,
        );
      });
    });

    test('a snapshot that simply does not exist (out of range) is not asked '
        'again in another session', () {
      final abs = car(const {
        '7D1': SimModule('7D9', {
          '1902FF': '59 02 FF 80 01 13 2F',
          '190A': '7F 19 12',
          '1904800113FF': '7F 19 31',
          '1003': '50 03 00 32 01 F4',
        }),
      });
      sim(abs, (rig) {
        final r = rig.drive(
          rig.adapter.inspectModule(
            VehicleProfile.hyundaiKia,
            VehicleModule.abs,
          ),
        )!;
        expect(r.faults.map((f) => f.code), ['B0001']);
        expect(r.monitored, isNull);
        expect(r.snapshots, isEmpty);
        expect(rig.elm.commands.where((c) => c == '1003'), isEmpty);
      });
    });

    test('a silent module is reported as such, not as healthy', () {
      sim(car(const {}), (rig) {
        final r = rig.drive(
          rig.adapter.inspectModule(
            VehicleProfile.hyundaiKia,
            VehicleModule.airbag,
          ),
        )!;
        expect(r.faults, isEmpty);
        expect(r.faultsRefusal, '7D2 → no reply');
        expect(r.monitored, isNull);
      });
    });

    test('a KWP maker (Mitsubishi) is read its own way, at the address that '
        'answers', () {
      final mitsu = car(const {
        '7A0': SimModule('7A1', {
          '1092': '50 92',
          '1800FF00': '58 01 42 41 E0',
        }),
      });
      sim(mitsu, (rig) {
        final r = rig.drive(
          rig.adapter.inspectModule(
            VehicleProfile.mitsubishi,
            VehicleModule.body,
          ),
        )!;
        expect(r.address.requestHex, '7A0');
        expect(r.faults.map((f) => f.code), ['C0241']);
        expect(r.monitored, isNull);
      });
    });
  });

  group('VIN without mode 09', () {
    // A Gulf-market car: the engine never answers 09 02.
    SimCar gulfCar(Map<String, String> engine) => SimCar(
      protocol: '6',
      responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
      modules: {'7E0': SimModule('7E8', engine)},
    );

    test('is read from the engine with 22 F190', () {
      sim(
        gulfCar(const {
          '22F190':
              '014\n0: 62 F1 90 4B 4E 41\n1: 46 32 34 31 43 42 4B\n2: 35 31 32 33 34 35 36',
        }),
        (rig) {
          expect(rig.drive(rig.adapter.getVin()), 'KNAF241CBK5123456');
          // Live polling's set-up is back afterwards.
          expect(rig.elm.header, '7DF');
        },
      );
    });

    test('falls back to KWP 1A 90 when 22 F190 is refused', () {
      final car = gulfCar(const {
        '22F190': '7F 22 11',
        '1A90':
            '013\n0: 5A 90 4B 4E 41 46\n1: 32 34 31 43 42 4B 35\n2: 31 32 33 34 35 36',
      });
      sim(car, (rig) {
        expect(rig.drive(rig.adapter.getVin()), 'KNAF241CBK5123456');
      });
    });

    test('is null, not garbage, when nothing gives one', () {
      sim(gulfCar(const {'22F190': '7F 22 31', '1A90': '7F 1A 11'}), (rig) {
        expect(rig.drive(rig.adapter.getVin()), isNull);
      });
    });
  });

  group('maker chosen by the driver', () {
    test('is used only when the VIN names no maker', () async {
      final fake = FakeOBDAdapter();
      addTearDown(fake.dispose);
      OBDService.setTestAdapter(fake);
      final obd = OBDService.instance;
      expect(obd.profileFor(null), isNull);
      await obd.chooseProfile(VehicleProfile.hyundaiKia);
      expect(obd.profileFor(null), VehicleProfile.hyundaiKia);
      // A readable VIN always wins over the choice.
      expect(obd.profileFor('JTDKN3DU0A0123456'), VehicleProfile.toyota);
      await obd.chooseProfile(null);
      expect(obd.profileFor(null), isNull);
    });

    test('every profile has a name a driver would recognise', () {
      for (final p in VehicleProfile.all) {
        expect(p.label, isNot(p.id), reason: p.id);
        expect(VehicleProfile.byId(p.id), p);
      }
    });
  });

  group('probeGmModules', () {
    // A 2012 Tahoe-like GM car: one module at node 0x41 (request 241,
    // single frames back on 541); every other node is silent.
    SimCar gmCar() => SimCar(
      protocol: '6',
      responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
      modules: const {
        '241': SimModule('541', {
          '3E': '7E',
          '1AB0': '5A B0 40',
          'A981FF': '7F A9 12',
        }),
      },
    );

    test('asks only GM nodes 241–25F, keeps what the answering one says '
        'raw, and puts the link back for live data', () {
      sim(gmCar(), (rig) {
        final progress = <int>[];
        final found = rig.drive(
          rig.adapter.probeGmModules(onProgress: (d, _) => progress.add(d)),
        )!;
        expect(found, hasLength(1));
        final m = found.single;
        expect(m.node, 0x01);
        expect(m.requestHex, '241');
        expect(m.presence.single, startsWith('541'));
        expect(m.address.join(), contains('5AB040'));
        expect(m.faults.join(), contains('7FA912'));
        expect(m.summary, contains('node 01 (241)'));
        expect(progress.last, 0x1F);

        final probed = rig.elm.probedHeaders
            .where((h) => h.length == 3)
            .map((h) => int.parse(h, radix: 16))
            .toSet();
        expect(probed, {for (var n = 1; n <= 0x1F; n++) 0x240 + n});

        expect(rig.elm.header, '7DF');
        expect(rig.elm.headers, isFalse);
        expect(rig.elm.canFilter, isNull);
      });
    });

    test('stops between nodes when asked', () {
      sim(gmCar(), (rig) {
        var asked = 0;
        final found = rig.drive(
          rig.adapter.probeGmModules(shouldStop: () => ++asked > 3),
        )!;
        expect(found, hasLength(1)); // node 01 answered before the stop
        final probed = rig.elm.probedHeaders.where((h) => h.length == 3);
        expect(probed.toSet().length, lessThanOrEqualTo(3));
      });
    });

    test('a GM VIN is recognised; other makers are not', () {
      expect(VehicleProfile.isGmVin('1GNSKBE07CR123456'), isTrue); // Tahoe
      expect(VehicleProfile.isGmVin('1GKS2CE02CR123456'), isTrue); // Yukon
      expect(VehicleProfile.isGmVin('WBA6A0C50ED000001'), isFalse);
      expect(VehicleProfile.isGmVin('JTDKN3DU0A0123456'), isFalse);
      expect(VehicleProfile.isGmVin(null), isFalse);
    });
  });

  group('discoverModules', () {
    SimCar unknownCar() => SimCar(
      protocol: '6',
      responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
      modules: const {
        // A module that answers on 708: 708 must never be probed itself.
        '700': SimModule('708', {'3E00': '7E 00'}),
        '7A0': SimModule('7A8', {
          '3E00': '7E 00',
          '22F197': '62 F1 97 41 42 53', // "ABS"
          '22F187': '62 F1 87 31 32 33', // "123"
          '1901FF': '59 01 FF 01 00 02',
        }),
        // There, but refusing: still a module.
        '7C6': SimModule('7CE', {'3E00': '7F 3E 11'}),
        // A 29-bit module, reached by switching the link for it.
        '18DA28F1': SimModule('18DAF128', {'3E00': '7E 00'}),
      },
    );

    test('finds every module that answers 3E 00, names what it can, and '
        'never sends below 0x700, to 7DF, to 7E8–7EF or to an answer ID', () {
      sim(unknownCar(), (rig) {
        final progress = <int>[];
        final found = rig.drive(
          rig.adapter.discoverModules(
            onProgress: (done, total) => progress.add(done),
          ),
        );
        final by = {for (final m in found) m.requestHex: m};
        expect(by.keys, containsAll(['700', '7A0', '7C6', '18DA28F1']));
        expect(found, hasLength(4));
        expect(by['700']!.responseHex, '708');
        expect(by['7A0']!.systemName, 'ABS');
        expect(by['7A0']!.partNumber, '123');
        expect(by['7A0']!.dtcCountReply, '5901FF010002');
        expect(by['7C6']!.reply, '7F3E11');
        expect(by['18DA28F1']!.responseHex, '18DAF128');
        expect(progress.last, 247 + 255); // 256 − 7DF − 7E8…7EF, 256 − F1

        final probed = rig.elm.probedHeaders
            .where((h) => h.length == 3)
            .map((h) => int.parse(h, radix: 16));
        expect(probed.every((id) => id >= 0x700), isTrue);
        expect(probed, isNot(contains(0x7DF)));
        expect(probed.where((id) => id >= 0x7E8 && id <= 0x7EF), isEmpty);
        expect(probed, isNot(contains(0x708)));
        expect(rig.elm.probedHeaders, isNot(contains('18DAF1F1')));

        // Live polling's set-up is back.
        expect(rig.elm.header, '7DF');
        expect(rig.elm.headers, isFalse);
        expect(rig.elm.canFilter, isNull);
        expect(rig.elm.selectedProtocol, '6');
      });
    });

    test('stopping ends the sweep between probes and skips naming', () {
      sim(unknownCar(), (rig) {
        var done = 0;
        final skip = rig.elm.commands.length;
        final found = rig.drive(
          rig.adapter.discoverModules(
            onProgress: (d, _) => done = d,
            shouldStop: () => done >= 20,
          ),
        );
        expect(done, 20);
        expect(found.map((m) => m.requestHex), ['700']);
        expect(rig.commandsAfter(skip), isNot(contains('22F197')));
        expect(rig.elm.header, '7DF');
      });
    });

    test('a stray frame in the 0x7xx range is not mistaken for a module', () {
      expect(DiscoveredModule.answersProbe('7E00'), isTrue);
      expect(DiscoveredModule.answersProbe('7F3E11'), isTrue);
      expect(DiscoveredModule.answersProbe('6201'), isFalse);
    });
  });

  group('MG, BYD, Haval', () {
    test('picked from the VIN', () {
      expect(VehicleProfile.forVin('LSJA24U60MS123456'), VehicleProfile.mg);
      expect(VehicleProfile.forVin('LGXCE4CB0N0123456'), VehicleProfile.byd);
      expect(VehicleProfile.forVin('LC0CE4CB0N0123456'), VehicleProfile.byd);
      expect(VehicleProfile.forVin('LGWEF5A50PH123456'), VehicleProfile.haval);
    });

    test('MG never polls the BCM, which can set off a locked car\'s alarm', () {
      expect(
        VehicleProfile.mg.modules.containsKey(VehicleModule.body),
        isFalse,
      );
      expect(
        VehicleProfile.mg.modules.values.map((a) => a.request),
        isNot(contains(0x740)),
      );
    });

    test('Haval\'s +0x40 ABS gets flow control aimed at it, so a long '
        'fault list completes', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          '782': SimModule('7C2', {
            '19020D': '00B\n0: 59 02 FF 40 35 11\n1: 2F 52 01 00 04 00 00',
          }),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final results = rig.drive(
          rig.adapter.scanModules(VehicleProfile.haval),
        );
        expect(results.single.module, VehicleModule.abs);
        expect(results.single.dtcs, ['C0035', '~C1201']);
        expect(rig.commandsAfter(skip), contains('ATFCSH782'));
      });
    });
  });

  group('Mazda', () {
    test('picked from the VIN, including the JM3 and Mexican-built ones', () {
      for (final vin in [
        'JM1BPACL0K1123456', // Mazda 3, Japan
        'JM3KFBDM0J0123456', // CX-5
        '3MZBPACL0KM123456', // Mazda 3, Mexico
        '3MVDMBBL0LM123456', // CX-30, Mexico
      ]) {
        expect(VehicleProfile.forVin(vin), VehicleProfile.mazda, reason: vin);
      }
    });

    test(
      'scans on the standard pairing: UDS 19 02, no flow-control set-up',
      () {
        final car = SimCar(
          protocol: '6',
          responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
          modules: const {
            // DSC with two faults: a two-frame answer, carried by the ELM's
            // own flow control because 768 is 760 + 8.
            '760': SimModule('768', {
              '19020D': '00B\n0: 59 02 FF 40 35 11\n1: 2F 52 01 00 04 00 00',
            }),
            '730': SimModule('738', {'19020D': '59 02 FF'}),
          },
        );
        sim(car, (rig) {
          final skip = rig.elm.commands.length;
          final results = rig.drive(
            rig.adapter.scanModules(VehicleProfile.mazda),
          );
          final by = {for (final r in results) r.module: r};
          expect(by[VehicleModule.abs]!.dtcs, ['C0035', '~C1201']);
          expect(by[VehicleModule.steering]!.status, ModuleScanStatus.read);
          expect(by[VehicleModule.airbag]!.status, ModuleScanStatus.noReply);
          expect(
            rig.commandsAfter(skip).where((c) => c.startsWith('ATFCSH')),
            isEmpty,
          );
        });
      },
    );
  });

  group('Honda', () {
    test('the failure-type byte stays part of the code', () {
      expect(
        Uds.parseDtcs(
          '5902FF'
          '9183112F'
          '91831304',
          failureType: true,
        ),
        ['B1183-11', '~B1183-13'],
      );
    });

    // VSA with two faults (a two-frame answer), a clean SRS and meter, no
    // EPS — on a car whose OBD-II answers on [protocol].
    SimCar honda(String protocol) => SimCar(
      protocol: protocol,
      responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
      modules: const {
        '18DA28F1': SimModule('18DAF128', {
          '19020D': '00B\n0: 59 02 FF 91 83 11\n1: 2F 50 12 34 04 00 00',
        }),
        '18DA53F1': SimModule('18DAF153', {'19020D': '59 02 FF'}),
        '18DA60F1': SimModule('18DAF160', {'19020D': '59 02 FF'}),
      },
    );

    void expectScan(List<ModuleScanResult> results) {
      final by = {for (final r in results) r.module: r};
      expect(by[VehicleModule.abs]!.dtcs, ['B1183-11', '~C1012-34']);
      expect(by[VehicleModule.airbag]!.status, ModuleScanStatus.read);
      expect(by[VehicleModule.cluster]!.status, ModuleScanStatus.read);
      expect(by[VehicleModule.steering]!.status, ModuleScanStatus.noReply);
      expect(by[VehicleModule.steering]!.detail, '18DA30F1 → no reply');
      expect(by.containsKey(VehicleModule.body), isFalse);
    }

    test('on a 29-bit link: priority and header apart, flow control aimed '
        'at the module, and the OBD-II header put back in 29-bit', () {
      sim(honda('7'), (rig) {
        final skip = rig.elm.commands.length;
        expectScan(rig.drive(rig.adapter.scanModules(VehicleProfile.honda)));
        final sent = rig.commandsAfter(skip);
        expect(
          sent,
          containsAll([
            'ATCP18',
            'ATSHDA28F1',
            'ATCRA18DAF128',
            'ATFCSH18DA28F1',
          ]),
        );
        expect(sent.where((c) => c.startsWith('ATSP')), isEmpty);
        expect(sent, isNot(contains('ATSH7DF')));
        expect(sent.sublist(sent.length - 4), containsAll(['ATSHDB33F1']));
        // Live data still answers afterwards.
        expect(rig.elm.selectedProtocol, isNot('6'));
      });
    });

    test('on an 11-bit link: switched to 29-bit for the modules only, and '
        'back to protocol 6 and 7DF afterwards', () {
      sim(honda('6'), (rig) {
        final skip = rig.elm.commands.length;
        expectScan(rig.drive(rig.adapter.scanModules(VehicleProfile.honda)));
        final sent = rig.commandsAfter(skip);
        expect(sent.where((c) => c == 'ATSP7'), hasLength(1));
        expect(sent.indexOf('ATSP6'), greaterThan(sent.indexOf('ATSP7')));
        expect(sent.last, 'ATST00');
        expect(sent, contains('ATSH7DF'));
        expect(rig.elm.selectedProtocol, '6');
        expect(rig.elm.header, '7DF');
      });
    });
  });

  group('Toyota KWP fault reads', () {
    SimCar toyotaKwp(Map<String, SimModule> modules) => SimCar(
      protocol: '6',
      responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
      modules: modules,
    );

    test('a module without service 0x19 is read with 13 80 instead', () {
      final car = toyotaKwp(const {
        // The airbag: UDS not supported, KWP answers with two codes.
        '780': SimModule('788', {
          '19020D': '7F 19 11',
          '1380': '53 02 80 10 41 23',
        }),
      });
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final results = rig.drive(
          rig.adapter.scanModules(VehicleProfile.toyota),
        );
        final airbag = results.firstWhere(
          (r) => r.module == VehicleModule.airbag,
        );
        expect(airbag.status, ModuleScanStatus.read);
        expect(airbag.dtcs, ['B0010', 'C0123']);
        // It asked the UDS way first, then the KWP way — and did not
        // waste a round trip opening a session that cannot help.
        final asked = rig
            .commandsAfter(skip)
            .where((c) => !c.startsWith('AT'))
            .toList();
        expect(asked.contains('1380'), isTrue);
        expect(asked.contains('1003'), isFalse);
      });
    });

    test('an empty KWP answer is "no faults", not a failure', () {
      final car = toyotaKwp(const {
        '780': SimModule('788', {'19020D': '7F 19 11', '1380': '53 00'}),
      });
      sim(car, (rig) {
        final airbag = rig
            .drive(rig.adapter.scanModules(VehicleProfile.toyota))
            .firstWhere((r) => r.module == VehicleModule.airbag);
        expect(airbag.status, ModuleScanStatus.read);
        expect(airbag.dtcs, isEmpty);
      });
    });

    test('a KWP answer carrying fewer codes than it promised is never '
        '"no faults"', () {
      final car = toyotaKwp(const {
        // Says three codes, sends one.
        '780': SimModule('788', {'19020D': '7F 19 11', '1380': '53 03 80 10'}),
      });
      sim(car, (rig) {
        final airbag = rig
            .drive(rig.adapter.scanModules(VehicleProfile.toyota))
            .firstWhere((r) => r.module == VehicleModule.airbag);
        expect(airbag.status, isNot(ModuleScanStatus.read));
        expect(airbag.dtcs, isEmpty);
      });
    });

    test('a module that has neither service reports what it sent', () {
      final car = toyotaKwp(const {
        '780': SimModule('788', {'19020D': '7F 19 11', '1380': '7F 13 11'}),
      });
      sim(car, (rig) {
        final airbag = rig
            .drive(rig.adapter.scanModules(VehicleProfile.toyota))
            .firstWhere((r) => r.module == VehicleModule.airbag);
        expect(airbag.status, ModuleScanStatus.refused);
        expect(airbag.detail, '780 → 7F 13 11 serviceNotSupported');
      });
    });

    test('a maker with no fallback still escalates the session instead', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          '6F1/01': SimModule('601', {
            '19020D': '7F 19 11',
            '1003': '50 03 00 32 01 F4',
            '1001': '50 01',
          }),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        rig.drive(rig.adapter.scanModules(VehicleProfile.bmw));
        final asked = rig
            .commandsAfter(skip)
            .where((c) => !c.startsWith('AT'))
            .toList();
        // BMW has no KWP fallback, so 0x19 unsupported still means "try a
        // session" rather than silently sending Toyota's request.
        expect(asked.contains('1380'), isFalse);
        expect(asked.contains('1003'), isTrue);
      });
    });
  });

  group('Volkswagen group', () {
    test('a VW VIN selects the VAG profile', () {
      expect(VehicleProfile.forVin('WVWZZZ1KZAW000001'), VehicleProfile.vag);
      expect(VehicleProfile.forVin('WAUZZZ8K9BA000001'), VehicleProfile.vag);
    });

    test('the addresses are the ODIS ones, not the VCDS numbers', () {
      final m = VehicleProfile.vag.modules;
      // Every one of these is a trap: the obvious guess from the two-digit
      // VCDS address is wrong, and for the body module it is worse than
      // wrong — 0x746 is the air-conditioning module and answers.
      expect(m[VehicleModule.abs]!.request, 0x713); // VCDS 03, not 0x703
      expect(m[VehicleModule.cluster]!.request, 0x714); // VCDS 17
      expect(m[VehicleModule.steering]!.request, 0x712); // VCDS 44
      expect(m[VehicleModule.body]!.request, 0x70E); // VCDS 09, never 0x746
      for (final e in m.entries) {
        final a = e.value;
        expect(a.request, isNot(0x746));
        // The gearbox is on the standard OBD-II pair instead.
        if (e.key == VehicleModule.transmission) continue;
        // Response is request + 0x6A throughout the body/chassis range.
        expect(a.response, a.request + 0x6A);
      }
    });

    test('scans each module on its own address', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          '713': SimModule('77D', {'19020D': '59 02 FF 51 03 00 08'}),
          '715': SimModule('77F', {'19020D': '59 02 FF'}),
        },
      );
      sim(car, (rig) {
        final results = rig.drive(rig.adapter.scanModules(VehicleProfile.vag));
        final byModule = {for (final r in results) r.module: r};
        // 51 03: the top two bits (01) make it a C code, the next two
        // its first digit, so 0x5103 reads as C1103.
        expect(byModule[VehicleModule.abs]!.status, ModuleScanStatus.read);
        expect(byModule[VehicleModule.abs]!.dtcs, ['C1103']);
        expect(byModule[VehicleModule.airbag]!.status, ModuleScanStatus.read);
        expect(byModule[VehicleModule.airbag]!.dtcs, isEmpty);
        expect(byModule[VehicleModule.body]!.status, ModuleScanStatus.noReply);
      });
    });

    test('service interval is read from the cluster, odometer included', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          '714': SimModule('77E', {
            '222243': '62 22 43 00 02', // 200 km since the last service
            '222260': '62 22 60 39 BC', // 14780 km remaining
            '222203': '62 22 03 42 B7', // odometer
          }),
        },
      );
      sim(car, (rig) {
        final data = rig.drive(rig.adapter.readServiceData(VehicleProfile.vag));
        expect(data.keys, [0x2243, 0x2260, 0x2203]);
        expect(data[0x2243], [0x00, 0x02]);
        expect(data[0x2260], [0x39, 0xBC]);
      });
    });

    test('no commands are claimed for this maker', () {
      expect(VehicleProfile.vag.centralLocking, isNull);
      expect(VehicleProfile.vag.actions, isEmpty);
      sim(toyota(), (rig) {
        final r = rig.drive(
          rig.adapter.setCentralLocking(VehicleProfile.vag, lock: true),
        );
        expect(r.status, CommandStatus.unsupported);
      });
    });
  });

  group('Toyota body module (gateway 0x750)', () {
    test('reads through extended addressing, with the reply leading with '
        'the module address rather than the tester', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: {
          // The Main Body ECU is KWP, so it refuses 0x19 and answers
          // 13 80 — exactly as a real Toyota does.
          '750/40': SimModule('758', const {
            '19020D': '7F 19 11',
            '1380': '53 01 80 10',
          }, replyAddress: '40'),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final results = rig.drive(
          rig.adapter.scanModules(VehicleProfile.toyota),
        );
        final body = results.firstWhere((r) => r.module == VehicleModule.body);
        expect(body.status, ModuleScanStatus.read);
        expect(body.dtcs, ['B0010']);
        // The gateway is addressed, and the reply filter is the module's
        // own byte, not BMW's tester byte.
        final sent = rig.commandsAfter(skip);
        expect(sent, containsAll(['ATSH750', 'ATCRA758', 'ATCEA40']));
        expect(sent, isNot(contains('ATCEAF1')));
      });
    });

    test('frames from another module sharing 0x758 are discarded', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: {
          // A different module behind the same gateway answers on the
          // same CAN ID, leading with its own address (0x2A, the TPMS).
          // Its frames must not be read as the body module's faults.
          '750/40': SimModule('758', const {
            '19020D': '7F 19 11',
            '1380': '53 00',
          }, replyAddress: '2A'),
        },
      );
      sim(car, (rig) {
        final body = rig
            .drive(rig.adapter.scanModules(VehicleProfile.toyota))
            .firstWhere((r) => r.module == VehicleModule.body);
        // Nothing addressed to us came back, so: no reply, never "clean".
        expect(body.status, isNot(ModuleScanStatus.read));
        expect(body.dtcs, isEmpty);
      });
    });
  });

  group('battery registration', () {
    test('sends the argless routine to the engine controller', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          '6F1/12': SimModule('612', {'3101F030': '71 01 F0 30'}),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.runAction(VehicleProfile.bmw, CarAction.registerBattery),
        );
        expect(r.status, CommandStatus.done);
        expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
          '3101F030',
        ]);
        // The DME, not the body module.
        expect(rig.commandsAfter(skip), contains('ATCEA12'));
      });
    });

    test('a refusal is reported, never as a registration', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          '6F1/12': SimModule('612', {'3101F030': '7F 31 22'}),
        },
      );
      sim(car, (rig) {
        final r = rig.drive(
          rig.adapter.runAction(VehicleProfile.bmw, CarAction.registerBattery),
        );
        expect(r.status, CommandStatus.refused);
        expect(r.ok, isFalse);
        expect(r.detail, '6F1/12 → 7F 31 22 conditionsNotCorrect');
      });
    });

    test('a maker without the routine is unsupported and sends nothing', () {
      for (final profile in [
        VehicleProfile.toyota,
        VehicleProfile.nissan,
        VehicleProfile.vag,
      ]) {
        sim(toyota(), (rig) {
          final skip = rig.elm.commands.length;
          final r = rig.drive(
            rig.adapter.runAction(profile, CarAction.registerBattery),
          );
          expect(r.status, CommandStatus.unsupported, reason: profile.id);
          expect(rig.commandsAfter(skip), isEmpty, reason: profile.id);
        });
      }
    });

    test('it is a service job, so it is not a comfort control', () {
      expect(CarAction.registerBattery.isComfort, isFalse);
      // Everything else is, so the smart key grid keeps all of them.
      for (final a in CarAction.values) {
        if (a != CarAction.registerBattery) {
          expect(a.isComfort, isTrue, reason: a.name);
        }
      }
    });
  });

  group('Nissan', () {
    SimCar nissanCar(Map<String, SimModule> modules) => SimCar(
      protocol: '6',
      responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
      modules: modules,
    );

    test('every request opens the 0xC0 session first', () {
      final car = nissanCar(const {
        '740': SimModule('760', {
          '10C0': '50 C0',
          '19020D': '59 02 FF 51 03 00 08',
        }),
      });
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final results = rig.drive(
          rig.adapter.scanModules(VehicleProfile.nissan),
        );
        final abs = results.firstWhere((r) => r.module == VehicleModule.abs);
        expect(abs.status, ModuleScanStatus.read);
        expect(abs.dtcs, ['C1103']);
        // The session precedes the read, for this module and every other.
        final sent = rig
            .commandsAfter(skip)
            .where((c) => !c.startsWith('AT'))
            .toList();
        expect(sent.first, '10C0');
        expect(sent.indexOf('10C0'), lessThan(sent.indexOf('19020D')));
      });
    });

    test('a module that never answers is still reported as no reply, not '
        'as a session failure', () {
      sim(nissanCar(const {}), (rig) {
        final results = rig.drive(
          rig.adapter.scanModules(VehicleProfile.nissan),
        );
        expect(results, hasLength(VehicleProfile.nissan.modules.length));
        expect(
          results.every((r) => r.status == ModuleScanStatus.noReply),
          isTrue,
        );
      });
    });

    test('lock and unlock go to the body computer as KWP 30 07', () {
      final car = nissanCar(const {
        '745': SimModule('765', {
          '10C0': '50 C0',
          '30070001': '70 00',
          '30070002': '70 00',
        }),
      });
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        expect(
          rig
              .drive(
                rig.adapter.setCentralLocking(
                  VehicleProfile.nissan,
                  lock: true,
                ),
              )
              .status,
          CommandStatus.done,
        );
        expect(
          rig
              .drive(
                rig.adapter.setCentralLocking(
                  VehicleProfile.nissan,
                  lock: false,
                ),
              )
              .status,
          CommandStatus.done,
        );
        final sent = rig
            .commandsAfter(skip)
            .where((c) => !c.startsWith('AT'))
            .toList();
        expect(sent, ['10C0', '30070001', '10C0', '30070002']);
      });
    });

    test('the Nissan lock is not claimed as verified on a real car', () {
      expect(CentralLocking.nissanBcm.verified, isFalse);
    });

    test('find car flashes the hazards then sounds the horn, on two '
        'different modules', () {
      final car = nissanCar(const {
        '745': SimModule('765', {'10C0': '50 C0', '304C2001': '70 00'}),
        '74D': SimModule('76D', {'10C0': '50 C0', '30050001': '70 00'}),
      });
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.runAction(VehicleProfile.nissan, CarAction.findCar),
        );
        expect(r.status, CommandStatus.done);
        expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
          '10C0',
          '304C2001',
          '10C0',
          '30050001',
        ]);
      });
    });

    test('a maker with no session sends none', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          '713': SimModule('77D', {'19020D': '59 02 FF'}),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        rig.drive(rig.adapter.scanModules(VehicleProfile.vag));
        expect(
          rig.commandsAfter(skip).where((c) => c.startsWith('10')),
          isEmpty,
        );
      });
    });
  });

  group('clearModuleDtcs', () {
    test('clears one module with 14 FFFFFF and reports the confirmation', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          '780': SimModule('788', {'14FFFFFF': '54'}),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.clearModuleDtcs(
            VehicleProfile.toyota,
            VehicleModule.airbag,
          ),
        );
        expect(r.status, CommandStatus.done);
        expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
          '14FFFFFF',
        ]);
      });
    });

    test('a refusal is reported, never as a successful clear', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          // conditionsNotCorrect: engine running, ignition off, etc.
          '780': SimModule('788', {'14FFFFFF': '7F 14 22'}),
        },
      );
      sim(car, (rig) {
        final r = rig.drive(
          rig.adapter.clearModuleDtcs(
            VehicleProfile.toyota,
            VehicleModule.airbag,
          ),
        );
        expect(r.status, CommandStatus.refused);
        expect(r.ok, isFalse);
        expect(r.detail, '780 → 7F 14 22 conditionsNotCorrect');
      });
    });

    test('a silent module is "no reply", not a clear', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {'780': SimModule('788', {})},
      );
      sim(car, (rig) {
        final r = rig.drive(
          rig.adapter.clearModuleDtcs(
            VehicleProfile.toyota,
            VehicleModule.airbag,
          ),
        );
        expect(r.status, CommandStatus.noReply);
      });
    });

    test('a module this maker has no address for sends nothing', () {
      const sparse = VehicleProfile(
        id: 'sparse',
        brands: ['nobody'],
        modules: {VehicleModule.abs: ModuleAddress(0x7B0, 0x7B8)},
      );
      sim(toyota(), (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.clearModuleDtcs(sparse, VehicleModule.airbag),
        );
        expect(r.status, CommandStatus.unsupported);
        expect(rig.commandsAfter(skip), isEmpty);
      });
    });

    test('BMW modules clear through extended addressing like any other '
        'request', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00', ..._noCodes},
        modules: const {
          '6F1/01': SimModule('601', {'14FFFFFF': '54'}),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.clearModuleDtcs(VehicleProfile.bmw, VehicleModule.airbag),
        );
        expect(r.status, CommandStatus.done);
        expect(rig.commandsAfter(skip), contains('ATCEA01'));
        expect(rig.elm.extendedAddress, isNull); // put back afterwards
      });
    });
  });

  group('readLockStatus', () {
    test('ZV_GESAMT decodes one byte per lock; "secured" counts as shut', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
        modules: const {
          // driver locked, passenger UNLOCKED, rears secured, tailgate
          // locked, rear screen an undefined value.
          '6F1/00': SimModule('600', {'22DA87': '62 DA 87 01 00 02 02 01 7A'}),
        },
      );
      sim(car, (rig) {
        final locks = rig.drive(rig.adapter.readLockStatus(VehicleProfile.bmw));
        expect(locks, {
          CarLock.driver: DoorLock.locked,
          CarLock.passenger: DoorLock.unlocked,
          CarLock.driverRear: DoorLock.secured,
          CarLock.passengerRear: DoorLock.secured,
          CarLock.tailgate: DoorLock.locked,
          CarLock.rearScreen: DoorLock.unknown,
        });
        expect(locks![CarLock.driverRear]!.isShut, isTrue);
        // An unreadable lock is never "shut".
        expect(locks[CarLock.rearScreen]!.isShut, isFalse);
      });
    });

    test('a short or missing answer is null, not "all unlocked"', () {
      final short = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
        modules: const {
          '6F1/00': SimModule('600', {'22DA87': '62 DA 87 01 00'}),
        },
      );
      sim(short, (rig) {
        expect(
          rig.drive(rig.adapter.readLockStatus(VehicleProfile.bmw)),
          isNull,
        );
      });
      final silent = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
        modules: const {'6F1/00': SimModule('600', {})},
      );
      sim(silent, (rig) {
        expect(
          rig.drive(rig.adapter.readLockStatus(VehicleProfile.bmw)),
          isNull,
        );
      });
    });

    test('a maker with no lock status read returns null without asking', () {
      sim(toyota(), (rig) {
        final skip = rig.elm.commands.length;
        expect(
          rig.drive(rig.adapter.readLockStatus(VehicleProfile.toyota)),
          isNull,
        );
        expect(rig.commandsAfter(skip), isEmpty);
      });
    });
  });

  group('runAction: windows', () {
    test('opening the windows is a RoutineControl start, not a write', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
        modules: const {
          '6F1/00': SimModule('600', {'3101A17840010032': '71 01 A1 78'}),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.runAction(VehicleProfile.bmw, CarAction.windowsOpen),
        );
        expect(r.status, CommandStatus.done);
        expect(
          rig.commandsAfter(skip).where((c) => !c.startsWith('AT')),
          ['3101A17840010032'], // all windows (0x40), open (0x01), 5 s
        );
      });
    });

    test('closing sends the close action, and a refusal is reported with '
        'the routine service in the detail', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
        modules: const {
          '6F1/00': SimModule('600', {'3101A17840020032': '7F 31 22'}),
        },
      );
      sim(car, (rig) {
        final r = rig.drive(
          rig.adapter.runAction(VehicleProfile.bmw, CarAction.windowsClose),
        );
        expect(r.status, CommandStatus.refused);
        expect(r.detail, '6F1/00 → 7F 31 22 conditionsNotCorrect');
      });
    });
  });

  group('runAction: comfort', () {
    SimCar jbbfOnly(Map<String, String> responses) => SimCar(
      protocol: '6',
      responses: const {'0100': '41 00 08 18 00 00'},
      modules: {'6F1/00': SimModule('600', responses)},
    );

    test('wipers, wheel heater and seat heater each send their own '
        'documented payload', () {
      final car = jbbfOnly(const {
        '2ED35D00010003': '6E D3 5D',
        '2ED074FF': '6E D0 74',
        '2ED72A0200C8': '6E D7 2A',
      });
      sim(car, (rig) {
        for (final action in [
          CarAction.wipersFront,
          CarAction.steeringWheelHeater,
          CarAction.seatHeaterPassenger,
        ]) {
          expect(
            rig.drive(rig.adapter.runAction(VehicleProfile.bmw, action)).status,
            CommandStatus.done,
            reason: action.name,
          );
        }
      });
    });

    test('the argless routines go out as a bare 31 01 + routine id', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
        modules: const {
          '6F1/72': SimModule('672', {'3101A322': '71 01 A3 22'}),
          '6F1/78': SimModule('678', {
            '3101A880': '71 01 A8 80',
            '3101A11A': '71 01 A1 1A',
          }),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        for (final action in [
          CarAction.mirrorSelfTest,
          CarAction.parkingHeaterOn,
          CarAction.parkingHeaterOff,
        ]) {
          expect(
            rig.drive(rig.adapter.runAction(VehicleProfile.bmw, action)).status,
            CommandStatus.done,
            reason: action.name,
          );
        }
        expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
          '3101A322',
          '3101A880',
          '3101A11A',
        ]);
      });
    });

    test('the interior light goes through the lamp function, not the '
        'permanently-off flag', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
        modules: const {
          '6F1/72': SimModule('672', {'2ED542001000FF': '6E D5 42'}),
        },
      );
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.runAction(VehicleProfile.bmw, CarAction.interiorLight),
        );
        expect(r.status, CommandStatus.done);
        expect(
          rig.commandsAfter(skip).where((c) => !c.startsWith('AT')),
          ['2ED542001000FF'], // element 0x10 = Innenlicht
        );
      });
    });

    test('an action this maker has no command for sends nothing', () {
      sim(toyota(), (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.runAction(VehicleProfile.toyota, CarAction.windowsOpen),
        );
        expect(r.status, CommandStatus.unsupported);
        expect(rig.commandsAfter(skip), isEmpty);
      });
    });
  });

  group('readServiceData', () {
    test('reads every identifier the cluster answers, raw, and skips the '
        'ones it does not implement', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
        modules: const {
          // KOMBI on 0x60: CBS block answers, 0x1003 does not.
          '6F1/60': SimModule('660', {
            // 62 10 01 then: count=2, then two records starting with the
            // known item codes 01 (oil) and 02 (front pads).
            '221001':
                '62 10 01 02 01 64 00 0F 3F 0B B8 01 FF FF 00 00 '
                '02 5A 00 0F 3F 05 DC 01 FF FF 00 00',
            '22D10D': '62 D1 0D 00 01 E2 40',
            '22D10A': '62 D1 0A 14',
          }),
        },
      );
      sim(car, (rig) {
        final data = rig.drive(rig.adapter.readServiceData(VehicleProfile.bmw));
        expect(data.keys, [0x1001, 0xD10D, 0xD10A]); // 0x1003 absent
        // Reported exactly as it came: the record layout is not guessed.
        expect(data[0xD10A], [0x14]);
        expect(data[0xD10D], [0x00, 0x01, 0xE2, 0x40]);
        final cbs = data[0x1001]!;
        expect(cbs.first, 2); // record count
        // Each record starts with a documented CBS item code.
        expect(bmwCbsItems.containsKey(cbs[1]), isTrue);
        expect(bmwCbsItems.containsKey(cbs[13]), isTrue);
      });
    });

    test('a cluster that answers nothing gives an empty map, not a guess', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
        modules: const {'6F1/60': SimModule('660', {})},
      );
      sim(car, (rig) {
        expect(
          rig.drive(rig.adapter.readServiceData(VehicleProfile.bmw)),
          isEmpty,
        );
      });
    });

    test('a maker with no known service read asks nothing', () {
      sim(toyota(), (rig) {
        final skip = rig.elm.commands.length;
        expect(
          rig.drive(rig.adapter.readServiceData(VehicleProfile.toyota)),
          isEmpty,
        );
        expect(rig.commandsAfter(skip), isEmpty);
      });
    });
  });

  group('runAction: findCar', () {
    SimCar withModules(Map<String, SimModule> modules) => SimCar(
      protocol: '6',
      responses: const {'0100': '41 00 08 18 00 00'},
      modules: modules,
    );

    test('hazards on the FRM then the horn on the JBBF', () {
      final car = withModules(const {
        '6F1/72': SimModule('672', {'2ED5420008001E': '6E D5 42'}),
        '6F1/00': SimModule('600', {'2ED2980190': '6E D2 98'}),
      });
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.runAction(VehicleProfile.bmw, CarAction.findCar),
        );
        expect(r.status, CommandStatus.done);
        expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
          '2ED5420008001E', // hazards, 3 s
          '2ED2980190', // horn, 400 ms
        ]);
      });
    });

    test('a wrong-length refusal is retried at the other width', () {
      final car = withModules(const {
        '6F1/72': SimModule('672', {
          '2ED5420008001E': '7F 2E 13', // incorrectMessageLength
          '2ED542081E': '6E D5 42', // the one-byte fallback
        }),
        '6F1/00': SimModule('600', {'2ED2980190': '6E D2 98'}),
      });
      sim(car, (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.runAction(VehicleProfile.bmw, CarAction.findCar),
        );
        expect(r.status, CommandStatus.done);
        expect(rig.commandsAfter(skip).where((c) => !c.startsWith('AT')), [
          '2ED5420008001E',
          '2ED542081E',
          '2ED2980190',
        ]);
      });
    });

    test('the horn failing does not pass as a success', () {
      final car = withModules(const {
        '6F1/72': SimModule('672', {'2ED5420008001E': '6E D5 42'}),
        '6F1/00': SimModule('600', {}), // JBBF silent
      });
      sim(car, (rig) {
        final r = rig.drive(
          rig.adapter.runAction(VehicleProfile.bmw, CarAction.findCar),
        );
        expect(r.status, CommandStatus.noReply);
        expect(r.detail, '6F1/00 → no reply');
      });
    });

    test('a maker with nothing to send is "unsupported"', () {
      sim(toyota(), (rig) {
        final skip = rig.elm.commands.length;
        final r = rig.drive(
          rig.adapter.runAction(VehicleProfile.toyota, CarAction.findCar),
        );
        expect(r.status, CommandStatus.unsupported);
        expect(rig.commandsAfter(skip), isEmpty);
      });
    });
  });

  group('readModuleData', () {
    test('service 22 on one module, multi-frame answer', () {
      final car = toyota(
        modules: const {
          '7B0': SimModule('7B8', {
            '22F190':
                '014\n0: 62 F1 90 4A 54 44\n1: 4B 4E 33 44 55 30 41\n'
                '2: 30 31 32 33 34 35 36',
            '22F18C': '7F 22 31',
          }),
        },
      );
      sim(car, (rig) {
        const abs = ModuleAddress(0x7B0, 0x7B8);
        final skip = rig.elm.commands.length;
        final data = rig.drive(rig.adapter.readModuleData(abs, Uds.didVin));
        expect(String.fromCharCodes(data!), 'JTDKN3DU0A0123456');
        expect(rig.commandsAfter(skip), [
          ...held,
          'ATSH7B0',
          'ATCRA7B8',
          '22F190',
          'ATAR',
          'ATSH7DF',
          ...released,
        ]);
        expect(rig.drive(rig.adapter.readModuleData(abs, 0xF18C)), isNull);
        expect(
          rig.drive(
            rig.adapter.readModuleData(
              const ModuleAddress(0x780, 0x788),
              Uds.didVin,
            ),
          ),
          isNull,
        );
      });
    });
  });

  group('OBDLiveData.unsupported', () {
    List<OBDLiveData> poll(Rig rig, int polls) {
      final frames = <OBDLiveData>[];
      final sub = rig.adapter.liveDataStream.listen(frames.add);
      rig.adapter.startLiveData();
      rig.async.elapse(Duration(seconds: 3 * polls + 2));
      rig.adapter.stopLiveData();
      rig.async.elapse(const Duration(seconds: 5));
      sub.cancel();
      return frames;
    }

    test('PIDs the bitmap rules out are unsupported from the first poll', () {
      sim(toyota(), (rig) {
        final d = poll(rig, 1).first;
        expect(d.rpm, 750);
        expect(d.isUnsupported(OBDReading.rpm), isFalse);
        expect(d.isUnsupported(OBDReading.coolantTemp), isFalse);
        for (final r in [
          OBDReading.throttle,
          OBDReading.fuelLevel,
          OBDReading.oilTemp,
          OBDReading.fuelTrimShortB2,
          OBDReading.o2B2S1,
          OBDReading.lambdaB1S1,
          OBDReading.fuelRailPressure,
          OBDReading.acceleratorPedal,
        ]) {
          expect(d.isUnsupported(r), isTrue, reason: r.name);
          expect(d.valueOf(r), isNull);
        }
        // No 0142 and the adapter has no ATRV: not known yet on poll 1.
        expect(d.isUnsupported(OBDReading.batteryVoltage), isFalse);
      });
    });

    test('an advertised PID that never answers becomes unsupported after '
        'three answered polls', () {
      final car = SimCar(
        protocol: '6',
        responses: const {
          '0100': '41 00 08 1A 00 00', // 05, 0C, 0D, 0F
          '010C': '41 0C 0B B8',
          '010D': '41 0D 00',
          '0105': '41 05 5A',
          // 010F advertised, but the ECU answers NO DATA.
        },
      );
      sim(car, (rig) {
        final frames = poll(rig, 4);
        expect(frames.length, greaterThanOrEqualTo(3));
        expect(frames[0].isUnsupported(OBDReading.intakeAirTemp), isFalse);
        expect(frames[1].isUnsupported(OBDReading.intakeAirTemp), isFalse);
        expect(frames[2].isUnsupported(OBDReading.intakeAirTemp), isTrue);
        expect(frames[2].isUnsupported(OBDReading.batteryVoltage), isTrue);
        expect(frames[2].isUnsupported(OBDReading.rpm), isFalse);
      });
    });

    test('a poll in which nothing answers proves nothing', () {
      final car = SimCar(
        protocol: '6',
        responses: const {'0100': '41 00 08 18 00 00'},
      );
      sim(car, (rig) {
        final frames = poll(rig, 4);
        expect(frames.last.isUnsupported(OBDReading.rpm), isFalse);
        expect(frames.last.isUnsupported(OBDReading.coolantTemp), isFalse);
      });
    });

    test('a default snapshot claims nothing', () {
      expect(const OBDLiveData().unsupported, isEmpty);
    });
  });

  group('OBDService.scanModules', () {
    late FakeOBDAdapter fake;

    setUp(() async {
      fake = FakeOBDAdapter();
      OBDService.setTestAdapter(fake);
      await OBDService.instance.initialize(MockBluetoothDevice());
    });
    tearDown(() => fake.dispose());

    test('uses the profile of the VIN\'s maker', () async {
      fake.moduleResults = const [
        ModuleScanResult(VehicleModule.abs, ModuleScanStatus.read, ['C0035']),
      ];
      final r = await OBDService.instance.scanModules('KMHD84LF0HU000001');
      expect(fake.scannedProfile, VehicleProfile.hyundaiKia);
      expect(r.single.dtcs, ['C0035']);
    });

    test('the outcome is pinned in the diagnostic log, maker part of the '
        'VIN only', () async {
      fake.moduleResults = const [
        ModuleScanResult(VehicleModule.abs, ModuleScanStatus.noReply),
      ];
      await OBDService.instance.scanModules('WBA6A0C50ED000001');
      expect(OBDLog.instance.pinned['Module scan'], [
        'maker "WBA" → profile bmw',
        'abs: noReply',
      ]);
      await OBDService.instance.scanModules(null);
      expect(
        OBDLog.instance.pinned['Module scan']!.single,
        contains('gave no VIN'),
      );
      expect(OBDService.instance.diagnosticReport(), isNot(contains('6A0C5')));
    });

    test('unknown maker or no VIN → no scan', () async {
      expect(await OBDService.instance.scanModules(null), isEmpty);
      expect(
        await OBDService.instance.scanModules('LS5A3DKE0NA000001'),
        isEmpty,
      );
      expect(fake.scannedProfile, isNull);
    });
  });
}
