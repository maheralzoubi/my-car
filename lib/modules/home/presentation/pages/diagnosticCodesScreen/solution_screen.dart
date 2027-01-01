import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/dtc_advice.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import 'dtc_code_info.dart';

/// What to do about one trouble code: can the car be driven, the likely
/// causes, what the owner can check, who can fix it and what clearing the
/// code does — from [DtcAdvice], labelled with how specific that advice is.
class SolutionScreen extends StatelessWidget {
  const SolutionScreen({super.key, required this.code});

  /// The same route arguments as the code details screen; `maker` (a
  /// `VehicleProfile.id`, when known) adds that maker's common causes.
  final Map<String, dynamic> code;

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final title =
        (lang == 'ar' ? code['title_ar'] ?? code['title'] : code['title'])
            as String? ??
        context.tr('diagnostic_code_fallback');
    final codeStr = code['code'] as String? ?? '—';
    final maker = code['maker'] is String ? code['maker'] as String : null;
    final advice = DtcAdvice.lookup(codeStr, maker: maker);
    final makerName = DtcAdvice.makerName(advice?.maker);
    final manufacturer = DtcCodeInfo(codeStr).isManufacturerSpecific;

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
                    Expanded(child: KitHeader(context.tr('solution'))),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20.w, 4.h, 20.w, 24.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _codeCard(codeStr, title, advice, context),
                      SizedBox(height: 22.h),
                      if (advice == null)
                        KitCard(
                          child: Text(
                            context.tr('dtc_advice_none'),
                            style: AppTextStyles.body,
                          ),
                        )
                      else ...[
                        if (manufacturer) ...[
                          _Notice(
                            context.tr('dtc_advice_manufacturer'),
                            tone: KitTone.cyan,
                            icon: Icons.factory_outlined,
                          ),
                          SizedBox(height: 16.h),
                        ],
                        _DriveCard(advice: advice, lang: lang),
                        SizedBox(height: 22.h),
                        if (makerName != null &&
                            advice.makerCauses.isNotEmpty) ...[
                          _Section(
                            title: context
                                .tr('dtc_advice_maker_causes')
                                .replaceAll('{maker}', makerName),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _List(
                                  [
                                    for (final c in advice.makerCauses)
                                      c.of(lang),
                                  ],
                                  numbered: true,
                                ),
                                if (advice.makerNote != null) ...[
                                  SizedBox(height: 12.h),
                                  _Notice(
                                    advice.makerNote!.of(lang),
                                    tone: KitTone.cyan,
                                    icon: Icons.info_outline_rounded,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          SizedBox(height: 22.h),
                        ],
                        _Section(
                          title: context.tr(
                            makerName != null && advice.makerCauses.isNotEmpty
                                ? 'dtc_advice_causes_any'
                                : 'dtc_advice_causes',
                          ),
                          child: _List(
                            [for (final c in advice.causes) c.of(lang)],
                            numbered: true,
                          ),
                        ),
                        if (advice.checks.isNotEmpty) ...[
                          SizedBox(height: 22.h),
                          _Section(
                            title: context.tr('dtc_advice_checks'),
                            child: _List(
                              [for (final c in advice.checks) c.of(lang)],
                            ),
                          ),
                        ],
                        SizedBox(height: 22.h),
                        _Section(
                          title: context.tr('dtc_advice_fix_title'),
                          child: _Line(
                            icon: advice.fixer == DtcFixer.workshop
                                ? Icons.home_repair_service_outlined
                                : Icons.handyman_outlined,
                            text: context.tr('dtc_fixer_${advice.fixer.name}'),
                          ),
                        ),
                        SizedBox(height: 22.h),
                        _Section(
                          title: context.tr('dtc_advice_clear_title'),
                          child: _Line(
                            icon: Icons.cleaning_services_outlined,
                            text: context.tr(
                              'dtc_clearing_${advice.clearing.name}',
                            ),
                          ),
                        ),
                        SizedBox(height: 18.h),
                        Text(
                          context.tr('dtc_advice_disclaimer'),
                          style: AppTextStyles.label.copyWith(
                            fontWeight: FontWeight.w400,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _codeCard(
    String codeStr,
    String title,
    DtcAdvice? advice,
    BuildContext context,
  ) {
    return KitCard(
      accent: AppColors.accentCyan,
      padding: EdgeInsets.all(20.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            codeStr,
            textDirection: TextDirection.ltr,
            style: AppTextStyles.headline.copyWith(
              fontWeight: FontWeight.w800,
              color: AppColors.accentCyan,
            ),
          ),
          SizedBox(height: 8.h),
          Text(title, style: AppTextStyles.title),
          if (advice != null) ...[
            SizedBox(height: 12.h),
            KitChip(
              context.tr('dtc_advice_match_${advice.match.name}'),
              tone: advice.match == DtcAdviceMatch.general
                  ? KitTone.neutral
                  : KitTone.cyan,
              icon: advice.match == DtcAdviceMatch.exact
                  ? Icons.verified_outlined
                  : Icons.category_outlined,
            ),
          ],
        ],
      ),
    );
  }
}

/// "Can I keep driving?" — the answer in its tone, then the code's own
/// warning when it has one.
class _DriveCard extends StatelessWidget {
  const _DriveCard({required this.advice, required this.lang});

  final DtcAdvice advice;
  final String lang;

  KitTone get _tone => switch (advice.urgency) {
    DtcUrgency.stop => KitTone.crit,
    DtcUrgency.soon => KitTone.warn,
    DtcUrgency.ok => KitTone.ok,
    DtcUrgency.depends => KitTone.neutral,
  };

  IconData get _icon => switch (advice.urgency) {
    DtcUrgency.stop => Icons.dangerous_outlined,
    DtcUrgency.soon => Icons.warning_amber_rounded,
    DtcUrgency.ok => Icons.check_circle_outline_rounded,
    DtcUrgency.depends => Icons.help_outline_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final tone = _tone;
    final key = 'dtc_urgency_${advice.urgency.name}';
    final note = advice.note?.of(lang);
    return _Section(
      title: context.tr('dtc_advice_drive_title'),
      accent: tone == KitTone.neutral ? null : tone.solid,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KitIconBadge(_icon, tone: tone),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr(key),
                        style: AppTextStyles.title.copyWith(
                          fontSize: 16.sp,
                          color: tone.color,
                        ),
                      ),
                      SizedBox(height: 4.h),
                      Text(
                        context.tr('${key}_sub'),
                        style: AppTextStyles.body.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (note != null) ...[
            SizedBox(height: 14.h),
            _Notice(note, tone: KitTone.warn, icon: Icons.priority_high_rounded),
          ],
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.accent});

  final String title;
  final Widget child;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(start: 4.w, bottom: 10.h),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: AppTextStyles.title.copyWith(
                fontSize: 16.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        KitCard(accent: accent, child: child),
      ],
    );
  }
}

/// Bulleted or numbered lines.
class _List extends StatelessWidget {
  const _List(this.items, {this.numbered = false});

  final List<String> items;
  final bool numbered;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: EdgeInsets.only(
              bottom: i == items.length - 1 ? 0 : 12.h,
            ),
            child: MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 22.w,
                    child: numbered
                        ? Text(
                            '${i + 1}.',
                            style: AppTextStyles.label.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.accentCyan,
                              height: 1.5,
                            ),
                          )
                        : Padding(
                            padding: EdgeInsets.only(top: 2.h),
                            child: Icon(
                              Icons.check_circle_outline_rounded,
                              size: 18.r,
                              color: AppColors.accentCyan,
                            ),
                          ),
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: Text(
                      items[i],
                      style: AppTextStyles.label.copyWith(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w400,
                        height: 1.5,
                        color: AppColors.textLight,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KitIconBadge(icon, tone: KitTone.cyan),
        SizedBox(width: 12.w),
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.label.copyWith(
              fontSize: 14.sp,
              fontWeight: FontWeight.w400,
              height: 1.5,
              color: AppColors.textLight,
            ),
          ),
        ),
      ],
    );
  }
}

/// A tinted callout for the one remark that matters most.
class _Notice extends StatelessWidget {
  const _Notice(this.text, {required this.tone, required this.icon});

  final String text;
  final KitTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(12.r),
      decoration: BoxDecoration(
        color: tone.soft,
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18.r, color: tone.color),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.label.copyWith(
                fontSize: 14.sp,
                fontWeight: FontWeight.w500,
                height: 1.5,
                color: tone.color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
