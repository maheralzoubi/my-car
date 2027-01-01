import 'package:flutter/material.dart';

import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/dtc_advice.dart';
import '../../../../../core/services/obd_modules.dart' show VehicleModule;
import 'dtc_code_info.dart';

/// The severity the app shows for [code]: the advice's driving verdict when
/// it has one, otherwise a guess from the code's shape (SAE-defined codes
/// are treated as critical, manufacturer ones as info).
String dtcSeverityFor(String code) {
  final fromAdvice = DtcAdvice.lookup(code)?.severity;
  if (fromAdvice != null) return fromAdvice;
  if (code.length < 2) return 'warning';
  return switch (code[1]) {
    '0' => 'critical',
    '1' => 'info',
    _ => 'warning',
  };
}

/// Whether [code] has a details screen worth opening (a well-formed OBD-II
/// trouble code; a leading `~` and case are ignored).
bool hasCodeDetail(String code) => DtcCodeInfo(code).isValid;

/// The name of [module] as the dashboard's lamps call it.
String moduleLabel(BuildContext context, VehicleModule module) =>
    context.tr(switch (module) {
      VehicleModule.abs => 'abs',
      VehicleModule.airbag => 'airbag',
      VehicleModule.crashSensor => 'module_crash_sensor',
      VehicleModule.steering => 'steering',
      VehicleModule.body => 'body',
      VehicleModule.cluster => 'module_cluster',
      VehicleModule.transmission => 'transmission',
    });

/// Opens the code details screen for [code] from a place that knows only
/// the code and, at best, its [description] in the current language (the
/// history, the code lookup, the dashboard) — not its freeze frame.
///
/// [module] is the module the code was read from, when it was not the
/// standard scan: its code may be the maker's own numbering ("930A12"),
/// which only that module's system can explain. [maker] (a
/// `VehicleProfile.id`) adds that maker's known causes.
Future<void> openCodeDetail(
  BuildContext context, {
  required String code,
  String? description,
  bool? pending,
  VehicleModule? module,
  String? maker,
}) {
  final info = DtcCodeInfo(code);
  final system = module != null
      ? moduleLabel(context, module)
      : info.categoryKey == null
      ? null
      : context.tr(info.categoryKey!);
  final text = description?.trim();
  return Navigator.pushNamed(
    context,
    AppRoutes.codeDetail,
    arguments: <String, dynamic>{
      'code': info.code,
      // A maker's own number says nothing about how serious it is.
      'severity': info.isValid
          ? dtcSeverityFor(info.code)
          : (pending == true ? 'info' : 'warning'),
      'pending': ?pending,
      'module': ?module?.name,
      'maker': ?maker,
      if (text != null && text.isNotEmpty) ...{
        'title': text,
        'title_ar': text,
        'description': text,
        'description_ar': text,
      },
      if (system != null) ...{'system': system, 'system_ar': system},
    },
  );
}
