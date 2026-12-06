import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

class SolutionScreen extends StatelessWidget {
  const SolutionScreen({super.key, required this.code});

  final Map<String, dynamic> code;

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final title =
        (isArabic ? code['title_ar'] ?? code['title'] : code['title'])
            as String? ??
        context.tr('diagnostic_code_fallback');
    final codeStr = code['code'] as String? ?? '—';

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
                      KitCard(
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
                          ],
                        ),
                      ),
                      SizedBox(height: 22.h),
                      Padding(
                        padding: EdgeInsetsDirectional.only(
                          start: 4.w,
                          bottom: 10.h,
                        ),
                        child: Semantics(
                          header: true,
                          child: Text(
                            context.tr('solution_details'),
                            style: AppTextStyles.title.copyWith(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      KitCard(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const KitIconBadge(
                              Icons.construction_rounded,
                              tone: KitTone.orange,
                            ),
                            SizedBox(width: 12.w),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    context
                                        .tr('solution_coming_soon')
                                        .replaceAll('{code}', codeStr),
                                    style: AppTextStyles.body,
                                  ),
                                  SizedBox(height: 8.h),
                                  Text(
                                    context.tr('solution_hint'),
                                    style: AppTextStyles.label.copyWith(
                                      fontWeight: FontWeight.w400,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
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
}
