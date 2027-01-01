import 'package:flutter/material.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/ai_mechanic_service.dart';
import '../../../../../core/services/pre_purchase.dart';
import 'ai_mechanic_screen.dart';

/// The AI mechanic as a buyer's advisor on a finished pre-purchase check:
/// what in the report should worry them, what to ask the seller, what a
/// workshop should confirm, and what justifies a lower price.
///
/// Only reads [PrePurchaseReport]; the report screen calls
/// [openPrePurchaseChat] from its result view.
AiMechanicScreen prePurchaseChat(
  PrePurchaseReport report, {
  AiMechanicService? service,
}) {
  // The model reads English; the user still gets answers in their language.
  final en = AppLocalizations(const Locale('en')).tr;

  AiCode code(String raw, {String? module}) {
    final pending = raw.startsWith('~');
    final c = pending ? raw.substring(1) : raw;
    return AiCode(
      c,
      pending: pending,
      module: module,
      advice: module == null
          ? offlineAdviceFor(c, maker: report.makerId)
          : null,
    );
  }

  final readiness = report.readiness;
  final clear = report.clearInfo;
  return AiMechanicScreen(
    service: service,
    purpose: AiPurpose.prePurchase,
    vehicle: AiVehicle.of(report.vin),
    codes: [
      for (final raw in report.engineCodes) code(raw),
      for (final m in report.modulesWithCodes)
        for (final raw in m.dtcs) code(raw, module: m.module.name),
    ],
    inspection: AiInspection(
      findings: [for (final f in report.findings) f.text(en)],
      distanceSinceClearKm: clear.distanceKm,
      warmUpsSinceClear: clear.warmUps,
      minutesSinceClear: clear.minutes,
      milDistanceKm: clear.milDistanceKm,
      milOn: readiness?.milOn,
      monitorsNotReady: [
        for (final m in readiness?.monitors ?? const [])
          if (m.isNotReady) m.name,
      ],
      modulesNotRead: [
        for (final m in report.modules)
          if (!m.wasRead) m.module.name,
      ],
      batteryVolts: report.batteryVolts,
    ),
  );
}

/// Opens [prePurchaseChat] on [report].
Future<void> openPrePurchaseChat(
  BuildContext context,
  PrePurchaseReport report,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    settings: const RouteSettings(name: AiMechanicScreen.routeName),
    builder: (_) => prePurchaseChat(report),
  ),
);
