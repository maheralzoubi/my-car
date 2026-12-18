import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/modules/home/presentation/pages/diagnosticCodesScreen/freeze_frame_info.dart';

void main() {
  group('freezeFrameHints', () {
    test('nothing notable, no hints', () {
      expect(freezeFrameHints({}), isEmpty);
      expect(
        freezeFrameHints({'Coolant': '90°C', 'Engine Load': '30.0%'}),
        isEmpty,
      );
    });

    test('cold engine at idle', () {
      expect(
        freezeFrameHints({
          'Coolant': '35°C',
          'Speed': '0 km/h',
          'RPM': '900 rpm',
        }),
        ['ff_hint_cold', 'ff_hint_idle'],
      );
    });

    test('hot engine at highway speed under load', () {
      expect(
        freezeFrameHints({
          'Coolant': '112°C',
          'Speed': '120 km/h',
          'Engine Load': '85.5%',
        }),
        ['ff_hint_hot', 'ff_hint_highway', 'ff_hint_high_load'],
      );
    });

    test('town driving', () {
      expect(freezeFrameHints({'Speed': '40 km/h'}), ['ff_hint_driving']);
    });

    test('revving while standing still is not idle', () {
      expect(
        freezeFrameHints({'Speed': '0 km/h', 'RPM': '3000 rpm'}),
        isEmpty,
      );
    });

    test('negative temperatures parse', () {
      expect(freezeFrameHints({'Coolant': '-5°C'}), ['ff_hint_cold']);
    });
  });

  group('labels and units', () {
    String tr(String k) => '<$k>';

    test('known keys are localized, unknown kept', () {
      expect(freezeFrameLabel('RPM', tr), '<report_sensor_rpm>');
      expect(freezeFrameLabel('Odd', tr), 'Odd');
    });

    test('unit suffixes are localized', () {
      expect(freezeFrameValue('850 rpm', tr), '850 <report_unit_rpm>');
      expect(freezeFrameValue('35 kPa', tr), '35 <unit_kpa>');
      expect(freezeFrameValue('45°C', tr), '45°C');
    });

    test('latin readings are isolated in RTL only', () {
      expect(freezeFrameLtr('91°C', true), '\u206691°C\u2069');
      expect(freezeFrameLtr('91°C', false), '91°C');
      expect(freezeFrameLtr('0 كم/س', true), '0 كم/س');
    });
  });
}
