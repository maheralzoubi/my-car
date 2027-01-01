import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/services/pre_purchase.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import '../aiMechanicScreen/pre_purchase_chat.dart';
import 'pre_purchase_pdf.dart';

/// One button that reads everything a buyer should know from the OBD port
/// — fault codes in the engine and every module we can reach, whether the
/// codes were cleared just before the sale, readiness, misfire counters,
/// battery — then gives one verdict and a PDF to send.
class PrePurchaseScreen extends StatefulWidget {
  const PrePurchaseScreen({super.key, this.loadFonts});

  /// Loads the PDF fonts (regular, bold). Defaults to the app's bundled
  /// IBM Plex Sans Arabic; tests pass their own.
  final Future<(pw.Font, pw.Font)> Function()? loadFonts;

  @override
  State<PrePurchaseScreen> createState() => _PrePurchaseScreenState();
}

enum _Step { vin, codes, readiness, cleared, modules, misfires, battery }

class _PrePurchaseScreenState extends State<PrePurchaseScreen> {
  final _obd = OBDService.instance;

  bool _running = false;
  final _done = <_Step>{};
  PrePurchaseReport? _report;
  bool _sharing = false;

  Future<void> _run() async {
    setState(() {
      _running = true;
      _done.clear();
      _report = null;
    });
    void mark(_Step s) {
      if (mounted) setState(() => _done.add(s));
    }

    await _obd.loadChosenProfile();
    final vin = _obd.lastVin ?? await _obd.getVin();
    final profile = _obd.profileFor(vin);
    mark(_Step.vin);
    final codes = await _obd.getDtcs();
    final codesUnread = _obd.dtcsUnread;
    mark(_Step.codes);
    final readiness = await _obd.getReadinessMonitors();
    mark(_Step.readiness);
    final cleared = await _obd.getClearInfo();
    mark(_Step.cleared);
    final modules = profile == null
        ? const <ModuleScanResult>[]
        : await _obd.scanModules(vin);
    mark(_Step.modules);
    final misfires = await _obd.getMisfireCounts();
    mark(_Step.misfires);
    final volts = await _obd.readBatteryVoltage();
    mark(_Step.battery);
    if (!mounted) return;
    setState(() {
      _running = false;
      _report = PrePurchaseReport(
        checkedAt: DateTime.now(),
        vin: vin,
        makerId: profile?.id,
        engineCodes: codes,
        codesUnread: codesUnread,
        modules: modules,
        readiness: readiness,
        clearInfo: cleared,
        misfires: misfires,
        batteryVolts: volts,
      );
    });
  }

  static Future<(pw.Font, pw.Font)> _bundledFonts() async => (
        pw.Font.ttf(
          await rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf'),
        ),
        pw.Font.ttf(
          await rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf'),
        ),
      );

  Future<void> _sharePdf(BuildContext buttonContext) async {
    final report = _report;
    if (report == null) return;
    setState(() => _sharing = true);
    final box = buttonContext.findRenderObject() as RenderBox?;
    final subject = context.tr('pp_title');
    try {
      final (regular, bold) = await (widget.loadFonts ?? _bundledFonts)();
      if (!mounted) return;
      final bytes = await buildPrePurchasePdf(
        report,
        tr: context.tr,
        rtl: Directionality.of(context) == TextDirection.rtl,
        regular: regular,
        bold: bold,
      );
      await Share.shareXFiles(
        [
          XFile.fromData(
            bytes,
            mimeType: 'application/pdf',
            name: 'pre-purchase-check.pdf',
          ),
        ],
        subject: subject,
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('pp_pdf_failed'))),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(12.w, 8.h, 20.w, 12.h),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.arrow_back, size: 22.r),
                      tooltip: context.tr('back'),
                      onPressed: () => Navigator.pop(context),
                      style: IconButton.styleFrom(
                        foregroundColor: AppColors.accentCyan,
                        backgroundColor: KitColors.card,
                        minimumSize: const Size.square(44),
                        side: const BorderSide(color: KitColors.line),
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(child: KitHeader(context.tr('pp_title'))),
                  ],
                ),
              ),
              Expanded(
                child: !_obd.isInitialized
                    ? _notConnected()
                    : ListView(
                        padding: EdgeInsets.fromLTRB(20.w, 4.h, 20.w, 24.h),
                        children: [
                          if (_report == null && !_running) _intro(),
                          if (_running) _progress(),
                          if (_report != null) ..._result(_report!),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _notConnected() {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 20.w),
        child: KitCard(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 28.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const KitIconBadge(
                Icons.bluetooth_disabled_rounded,
                tone: KitTone.crit,
                size: 64,
                bordered: true,
              ),
              SizedBox(height: 16.h),
              Text(
                context.tr('no_obd_connected'),
                textAlign: TextAlign.center,
                style: AppTextStyles.title,
              ),
              SizedBox(height: 20.h),
              KitButton(
                label: context.tr('go_to_connection'),
                icon: Icons.bluetooth_searching_rounded,
                onPressed: () =>
                    Navigator.pushNamed(context, AppRoutes.connectionscreen),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _intro() {
    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('pp_intro'),
            style: AppTextStyles.body.copyWith(height: 1.5),
          ),
          SizedBox(height: 10.h),
          Text(
            context.tr('pp_disclaimer'),
            style: AppTextStyles.caption.copyWith(
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
          SizedBox(height: 16.h),
          KitButton(
            label: context.tr('pp_start'),
            icon: Icons.fact_check_outlined,
            onPressed: _run,
          ),
        ],
      ),
    );
  }

  Widget _progress() {
    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.tr('pp_running'), style: AppTextStyles.title),
          SizedBox(height: 12.h),
          for (final s in _Step.values)
            Padding(
              padding: EdgeInsets.only(bottom: 8.h),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 18.r,
                    child: _done.contains(s)
                        ? Icon(
                            Icons.check_circle_rounded,
                            size: 18.r,
                            color: KitTone.ok.color,
                          )
                        : const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accentCyan,
                          ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: Text(
                      context.tr('pp_step_${s.name}'),
                      style: AppTextStyles.label,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _result(PrePurchaseReport r) {
    final (KitTone tone, IconData icon) = switch (r.level) {
      PpLevel.ok => (KitTone.ok, Icons.verified_outlined),
      PpLevel.warn => (KitTone.warn, Icons.warning_amber_rounded),
      PpLevel.crit => (KitTone.crit, Icons.report_gmailerrorred_rounded),
    };
    KitTone toneOf(PpLevel l) => switch (l) {
          PpLevel.ok => KitTone.ok,
          PpLevel.warn => KitTone.warn,
          PpLevel.crit => KitTone.crit,
        };
    return [
      KitCard(
        key: const Key('pp_verdict'),
        accent: tone.solid,
        child: Row(
          children: [
            KitIconBadge(icon, tone: tone, size: 44, bordered: true),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                context.tr('pp_level_${r.level.name}'),
                style: AppTextStyles.title.copyWith(color: tone.color),
              ),
            ),
          ],
        ),
      ),
      SizedBox(height: 14.h),
      KitCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final f in r.findings)
              Padding(
                padding: EdgeInsets.only(bottom: 10.h),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: 5.h),
                      child: Container(
                        width: 8.r,
                        height: 8.r,
                        decoration: BoxDecoration(
                          color: toneOf(f.level).solid,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Text(
                        f.text(context.tr),
                        style: AppTextStyles.label.copyWith(
                          fontWeight: FontWeight.w400,
                          height: 1.5,
                          color: AppColors.textLight,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Text(
              context.tr('pp_disclaimer'),
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
      SizedBox(height: 14.h),
      Builder(
        builder: (buttonContext) => KitButton(
          label: context.tr('pp_share_pdf'),
          icon: Icons.picture_as_pdf_outlined,
          isLoading: _sharing,
          onPressed: _sharing ? null : () => _sharePdf(buttonContext),
        ),
      ),
      SizedBox(height: 10.h),
      KitButton(
        key: const ValueKey('pp-ask-ai'),
        label: context.tr('ai_open_pp'),
        icon: Icons.auto_awesome_rounded,
        variant: KitButtonVariant.raised,
        onPressed: () => openPrePurchaseChat(context, r),
      ),
      SizedBox(height: 10.h),
      KitButton(
        label: context.tr('pp_again'),
        icon: Icons.replay_rounded,
        variant: KitButtonVariant.ghost,
        onPressed: _running ? null : _run,
      ),
    ];
  }
}
