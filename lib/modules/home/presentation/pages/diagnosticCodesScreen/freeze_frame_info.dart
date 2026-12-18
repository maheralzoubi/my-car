/// The freeze frame (OBD mode 02): the sensor readings the engine computer
/// stored at the moment a fault was set. The adapter reports it with
/// English keys ("RPM", "Coolant") and values carrying their unit
/// ("850 rpm", "45°C", "12.5%"); this turns it into localized rows and
/// into plain-language hints about *when* the fault happened.
library;

const _labelKeys = {
  'RPM': 'report_sensor_rpm',
  'Speed': 'report_sensor_speed',
  'Coolant': 'report_sensor_coolant',
  'Engine Load': 'report_sensor_load',
  'Air Temp': 'report_sensor_iat',
  'Throttle': 'report_sensor_throttle',
  'Fuel Trim': 'ff_fuel_trim',
  'MAP': 'ff_map',
};

const _unitKeys = {
  ' rpm': 'report_unit_rpm',
  ' km/h': 'unit_kmh',
  ' kPa': 'unit_kpa',
};

/// Localized name of a freeze-frame reading (unknown keys unchanged).
String freezeFrameLabel(String name, String Function(String) tr) {
  final key = _labelKeys[name];
  return key == null ? name : tr(key);
}

/// Localizes the unit suffix of a freeze-frame value ("850 rpm" …).
String freezeFrameValue(String value, String Function(String) tr) {
  for (final e in _unitKeys.entries) {
    if (value.endsWith(e.key)) {
      return '${value.substring(0, value.length - e.key.length)} '
          '${tr(e.value)}';
    }
  }
  return value;
}

/// The leading number of a value such as "45°C" or "-3.1%".
double? _number(String? value) {
  if (value == null) return null;
  final m = RegExp(r'^-?\d+(?:\.\d+)?').firstMatch(value.trim());
  return m == null ? null : double.tryParse(m[0]!);
}

/// Localization keys describing the conditions in [frame] — the engine
/// was cold, idling, at highway speed, under heavy load. Only what the
/// readings show; empty when they show nothing notable.
List<String> freezeFrameHints(Map<String, String> frame) {
  final coolant = _number(frame['Coolant']);
  final speed = _number(frame['Speed']);
  final rpm = _number(frame['RPM']);
  final load = _number(frame['Engine Load']);
  return [
    if (coolant != null && coolant < 60) 'ff_hint_cold',
    if (coolant != null && coolant >= 110) 'ff_hint_hot',
    if (speed != null && speed == 0 && (rpm == null || rpm < 1200))
      'ff_hint_idle'
    else if (speed != null && speed >= 80)
      'ff_hint_highway'
    else if (speed != null && speed > 0)
      'ff_hint_driving',
    if (load != null && load >= 70) 'ff_hint_high_load',
  ];
}

final _arabicLetters = RegExp(
  '[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
);

/// Wraps a reading made only of digits and Latin units ("91°C") in a
/// left-to-right isolate inside right-to-left text, so it does not show
/// as "C°91". Readings with an Arabic unit are left alone.
String freezeFrameLtr(String value, bool rtl) =>
    rtl && !_arabicLetters.hasMatch(value) ? '\u2066$value\u2069' : value;
