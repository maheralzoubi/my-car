import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../../core/services/engine_checks.dart';
import '../../../../../core/services/inspection_readiness.dart';
import '../../../../../core/services/obd_modules.dart';
import '../../../../../core/services/pre_purchase.dart';

/// The pre-purchase report as an A4 PDF in the app's language:
/// right-to-left with the app's Arabic font for Arabic. Fonts are passed
/// in so the caller decides how to load them (asset bundle in the app, the
/// file on disk in tests).
///
/// Every value (codes, numbers, the date, the VIN) is a span of its own.
/// The pdf package's bidi pass works per span, and inside one Arabic span
/// it splits mixed runs: "480A12" came out as "480 … A12" and the date
/// reversed, while Unicode direction marks print as empty boxes.
Future<Uint8List> buildPrePurchasePdf(
  PrePurchaseReport r, {
  required String Function(String) tr,
  required bool rtl,
  required pw.Font regular,
  required pw.Font bold,
}) async {
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
    title: tr('pp_title'),
  );

  const crit = PdfColor.fromInt(0xFFC62828);
  const warn = PdfColor.fromInt(0xFFB26A00);
  const ok = PdfColor.fromInt(0xFF2E7D32);
  const muted = PdfColor.fromInt(0xFF666666);
  PdfColor colorOf(PpLevel l) => switch (l) {
        PpLevel.crit => crit,
        PpLevel.warn => warn,
        PpLevel.ok => ok,
      };

  pw.Widget heading(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
        child: pw.Text(
          text,
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 13),
        ),
      );

  /// One line made of [parts], each its own span (see above).
  pw.Widget line(List<Object?> parts, {PdfColor? color, double size = 10.5}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 3),
        child: pw.RichText(
          text: pw.TextSpan(
            style: pw.TextStyle(fontSize: size, color: color),
            children: [
              for (final p in parts)
                if (p != null && '$p'.isNotEmpty) pw.TextSpan(text: '$p'),
            ],
          ),
        ),
      );

  /// [template] split around its `{name}` placeholders, each value a part.
  List<Object?> fill(String template, Map<String, Object?> values) {
    final parts = <Object?>[];
    final re = RegExp(r'\{(\w+)\}');
    var at = 0;
    for (final m in re.allMatches(template)) {
      parts.add(template.substring(at, m.start));
      parts.add(values.containsKey(m[1]) ? values[m[1]] : m[0]);
      at = m.end;
    }
    parts.add(template.substring(at));
    return parts;
  }

  final date =
      '${r.checkedAt.year}-${r.checkedAt.month.toString().padLeft(2, '0')}-'
      '${r.checkedAt.day.toString().padLeft(2, '0')}';
  final findings = r.findings;
  final readiness = r.readiness;
  final cleared = r.clearInfo;

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      build: (_) => [
        pw.Text(
          tr('pp_title'),
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 20),
        ),
        pw.SizedBox(height: 4),
        line(['${tr('report_date')}: ', date], color: muted),
        if (r.vin != null) line(['${tr('pp_vin')}: ', r.vin], color: muted),
        pw.SizedBox(height: 10),
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: colorOf(r.level), width: 1.5),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          ),
          child: pw.Text(
            tr('pp_level_${r.level.name}'),
            style: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 14,
              color: colorOf(r.level),
            ),
          ),
        ),
        heading(tr('pp_findings')),
        for (final f in findings)
          line(
            [
              ...fill('• ${tr(f.key)}', {
                for (final e in f.params.entries)
                  e.key: e.key == 'module'
                      ? tr('pp_module_${e.value}')
                      : e.value,
              }),
            ],
            color: colorOf(f.level),
          ),

        heading(tr('pp_sec_engine')),
        if (r.engineCodes.isEmpty)
          line([tr('report_no_codes')])
        else ...[
          if (r.confirmedCodes.isNotEmpty)
            line(['${tr('dtc_confirmed')}: ', r.confirmedCodes.join(', ')]),
          if (r.pendingCodes.isNotEmpty)
            line(['${tr('dtc_pending')}: ', r.pendingCodes.join(', ')]),
        ],

        if (r.modules.isNotEmpty) ...[
          heading(tr('pp_sec_modules')),
          for (final m in r.modules)
            line([
              '${tr('pp_module_${m.module.name}')}: ',
              switch (m.status) {
                ModuleScanStatus.read =>
                  m.dtcs.isEmpty ? tr('pp_mod_clean') : m.dtcs.join(', '),
                ModuleScanStatus.noReply => tr('pp_mod_no_reply'),
                _ => tr('pp_mod_refused'),
              },
            ]),
        ],

        heading(tr('pp_sec_readiness')),
        if (readiness == null || readiness.monitors.isEmpty)
          line([tr('pp_none_reported')])
        else
          line([
            tr(switch (InspectionReadiness.of(readiness).verdict) {
              InspectionVerdict.notReady => 'insp_not_ready',
              InspectionVerdict.milOn => 'insp_mil',
              _ => 'insp_ready',
            }),
          ]),
        if (!cleared.isEmpty &&
            (cleared.distanceKm != null || cleared.warmUps != null))
          line(fill(tr('clr_last'), {'since': null}).expand((p) sync* {
            if (p != null) {
              yield p;
              return;
            }
            // {since}: km and warm-ups, each number its own span.
            if (cleared.distanceKm != null) {
              yield* fill(tr('clr_since_km'), {'n': cleared.distanceKm});
            }
            if (cleared.distanceKm != null && cleared.warmUps != null) {
              yield ' · ';
            }
            if (cleared.warmUps != null) {
              yield* fill(tr('clr_since_warmups'), {'n': cleared.warmUps});
            }
          }).toList()),

        heading(tr('eh_misfire_title')),
        if (r.misfires.isEmpty)
          line([tr('eh_misfire_unsupported')])
        else
          for (final e in (r.misfires.entries.toList()
            ..sort((a, b) => a.key.compareTo(b.key))))
            line(
              [
                ...fill(tr('eh_cylinder'), {'n': e.key}),
                ': ',
                ...fill(tr('eh_misfire_counts'), {
                  'recent': e.value.recent ?? '—',
                  'avg': e.value.average ?? '—',
                }),
              ],
              color: MisfireCheck.level(e.value) == MisfireLevel.none
                  ? null
                  : warn,
            ),

        if (r.batteryVolts != null) ...[
          heading(tr('pp_sec_battery')),
          line([r.batteryVolts!.toStringAsFixed(1), ' ${tr('batt_unit_v')}']),
        ],

        pw.SizedBox(height: 18),
        line([tr('pp_disclaimer')], color: muted, size: 9),
        line([tr('report_generated_by')], color: muted, size: 9),
      ],
    ),
  );
  return doc.save();
}
