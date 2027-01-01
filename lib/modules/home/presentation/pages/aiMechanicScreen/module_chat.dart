import 'package:flutter/material.dart';

import '../../../../../core/services/ai_mechanic_service.dart';
import '../../../../../core/services/obd_service.dart';
import 'ai_mechanic_screen.dart';

/// A module's faults as the AI mechanic takes them: each with the module
/// it came from and, in words, what its status byte says — so a maker code
/// the app has no description for still arrives with everything known
/// about it.
List<AiCode> moduleAiCodes(
  VehicleModule module,
  List<DtcRecord> faults, {
  Map<String, String> descriptions = const {},
}) => [
  for (final f in faults)
    AiCode(
      f.code,
      module: module.name,
      pending: f.pending && !f.confirmed && !f.activeNow,
      description: [
        ?descriptions[f.saeCode],
        if (f.activeNow) 'failing right now',
        if (f.confirmed && !f.activeNow) 'stored, not failing right now',
        if (f.lampOn) 'turns the warning lamp on',
        if (f.failureType case final t? when t != 0)
          'failure type 0x${t.toRadixString(16).toUpperCase().padLeft(2, '0')}',
      ].join('; '),
    ),
];

/// A lamp's codes, as the lamp sheet holds them ("930A12", or "~930A12"
/// when only pending). Engine codes (P…) on the same lamp came from the
/// standard scan, not from [module], so they are not tagged with it.
List<AiCode> lampAiCodes(VehicleModule? module, List<String> codes) => [
  for (final c in codes)
    if (c.startsWith('~') ? c.substring(1) : c case final code)
      AiCode(
        code,
        module: code.startsWith('P') ? null : module?.name,
        pending: c.startsWith('~'),
      ),
];

/// Opens the AI mechanic on [codes] of the car with this [vin]: it starts
/// by explaining them.
Future<void> openModuleChat(
  BuildContext context,
  String? vin,
  List<AiCode> codes,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    settings: const RouteSettings(name: AiMechanicScreen.routeName),
    builder: (_) =>
        AiMechanicScreen(vehicle: AiVehicle.of(vin), codes: codes),
  ),
);
