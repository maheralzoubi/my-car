import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/dtc_advice.dart';
import 'package:mycar/core/services/dtc_part_guide.dart';
import 'package:mycar/core/services/obd_modules.dart';

/// Every guide there is: one per part, one per module of a deep check.
final _all = <String, DtcPartGuide>{
  for (final part in DtcPart.values) part.name: DtcPartGuide.of(part),
  for (final m in VehicleModule.values)
    'module ${m.name}': DtcPartGuide.ofModule(m),
};

void main() {
  group('every part and every module has a complete guide', () {
    for (final entry in _all.entries) {
      test(entry.key, () {
        final g = entry.value;
        for (final bi in [g.name, g.what, g.fault, g.ifIgnored, g.where]) {
          expect(bi.en.trim(), isNotEmpty);
          expect(bi.ar.trim(), isNotEmpty);
        }
        expect(g.symptoms.length, greaterThanOrEqualTo(2));
        for (final s in g.symptoms) {
          expect(s.en.trim(), isNotEmpty);
          expect(s.ar.trim(), isNotEmpty);
        }
        expect(g.figures, isNotEmpty);
        expect(g.figures.length, lessThanOrEqualTo(2));
        for (final f in g.figures) {
          expect(File(f.asset).existsSync(), isTrue, reason: f.asset);
          expect(f.caption.en.trim(), isNotEmpty);
          expect(f.caption.ar.trim(), isNotEmpty);
        }
      });
    }
  });

  test('Arabic texts are Arabic, English texts are not', () {
    final arabic = RegExp(r'[\u0600-\u06FF]');
    for (final g in _all.values) {
      for (final bi in [
        g.name,
        g.what,
        g.fault,
        g.ifIgnored,
        g.where,
        ...g.symptoms,
        for (final f in g.figures) f.caption,
      ]) {
        expect(arabic.hasMatch(bi.ar), isTrue, reason: bi.ar);
        expect(arabic.hasMatch(bi.en), isFalse, reason: bi.en);
      }
    }
  });

  test('every drawing in assets/dtc_guide is used, and the car exists', () {
    final used = {
      DtcZone.carAsset,
      for (final g in _all.values)
        for (final f in g.figures) f.asset,
    };
    final onDisk = Directory('assets/dtc_guide')
        .listSync()
        .whereType<File>()
        .map((f) => f.path)
        .where((p) => p.endsWith('.svg'))
        .toSet();
    expect(onDisk.difference(used), isEmpty, reason: 'unused drawings');
    expect(used.difference(onDisk), isEmpty, reason: 'missing drawings');
  });

  test('the drawings avoid what flutter_svg cannot draw', () {
    for (final f in Directory('assets/dtc_guide').listSync().whereType<File>()) {
      final svg = f.readAsStringSync();
      for (final tag in ['<text', '<style', '<filter', '<mask', '<image']) {
        expect(svg.contains(tag), isFalse, reason: '${f.path} has $tag');
      }
    }
  });

  test('car markers sit inside the drawing', () {
    for (final zone in DtcZone.values) {
      expect(zone.spots, isNotEmpty);
      for (final s in zone.spots) {
        expect(s.x, inInclusiveRange(0.05, 0.95));
        expect(s.y, inInclusiveRange(0.05, 0.95));
      }
    }
  });

  group('lookup', () {
    String name(String code) => DtcPartGuide.lookup(code)!.guide.name.en;
    DtcAdviceMatch match(String code) => DtcPartGuide.lookup(code)!.match;

    test('a code with its own entry', () {
      expect(name('P0420'), 'Catalytic converter');
      expect(match('P0420'), DtcAdviceMatch.exact);
      expect(name('P0128'), 'Thermostat');
      expect(name('P0300'), contains('misfire'));
    });

    test('a code from a group', () {
      expect(name('P0302'), contains('misfire'));
      expect(match('P0302'), DtcAdviceMatch.family);
      expect(name('P0135'), contains('Oxygen'));
      expect(name('P0171'), contains('lean'));
      expect(name('P0172'), contains('rich'));
      expect(name('P0340'), contains('Camshaft position'));
      expect(name('C0040'), contains('Wheel speed'));
      expect(name('B0001'), contains('Airbags'));
      expect(name('U0100'), contains('Communication'));
    });

    test('a manufacturer code gets its system only', () {
      expect(match('P1234'), DtcAdviceMatch.general);
      expect(name('P1234'), contains('powertrain'));
      expect(name('C1234'), contains('Chassis'));
      expect(name('B1234'), 'Body electrics');
    });

    test('a fault from a module: its system answers when the code cannot', () {
      DtcPartGuide of(VehicleModule m) => DtcPartGuide.ofModule(m);

      // A maker's own numbering: nothing without the module, its system with.
      expect(DtcPartGuide.lookup('930A12'), isNull);
      final bmw = DtcPartGuide.lookup('930A12', module: VehicleModule.airbag)!;
      expect(bmw.guide, same(of(VehicleModule.airbag)));
      expect(bmw.match, DtcAdviceMatch.general);
      expect(
        DtcPartGuide.lookup('5E20', module: VehicleModule.abs)!.guide.name.en,
        contains('ABS'),
      );

      // A manufacturer-range code: the module knows more than its letter.
      final honda = DtcPartGuide.lookup('B1183', module: VehicleModule.airbag)!;
      expect(honda.guide, same(of(VehicleModule.airbag)));
      expect(honda.match, DtcAdviceMatch.general);

      // A code with a group of its own keeps it, whatever module read it.
      final lost = DtcPartGuide.lookup('U0100', module: VehicleModule.abs)!;
      expect(lost.guide, same(DtcPartGuide.of(DtcPart.network)));
      expect(lost.match, DtcAdviceMatch.family);
      expect(
        DtcPartGuide.lookup('C0040', module: VehicleModule.abs)!.guide,
        same(DtcPartGuide.of(DtcPart.wheelSpeed)),
      );
    });

    test('the gearbox module explains its own code, not P0700', () {
      final own = DtcPartGuide.ofModule(VehicleModule.transmission);
      final generic = DtcPartGuide.of(DtcPart.transmission);
      expect(own.fault.en, isNot(generic.fault.en));
      expect(own.what.en, generic.what.en);
      expect(own.figures, generic.figures);
    });

    test('pending prefix and case are ignored; junk gives nothing', () {
      expect(name('~p0420'), 'Catalytic converter');
      expect(DtcPartGuide.lookup('hello'), isNull);
      expect(DtcPartGuide.lookup(''), isNull);
    });
  });
}
