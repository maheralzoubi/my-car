import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/constants/constants.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/ui_kit/ui_kit.dart';
import '../widgets/counter_card.dart';
import '../widgets/welcome_header.dart';

/// Orange roadside shortcut card.
class _RoadsideBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return KitCard(
      accent: AppColors.accentOrange,
      onTap: () => Navigator.of(context).pushNamed(AppRoutes.roadside),
      child: Row(
        children: [
          const KitIconBadge(
            Icons.local_shipping_outlined,
            tone: KitTone.orange,
            size: 48,
            bordered: true,
          ),
          SizedBox(width: 14.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('roadside_assistance'),
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  context.tr('roadside_banner_sub'),
                  style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                ),
              ],
            ),
          ),
          SizedBox(width: 8.w),
          Icon(
            Icons.arrow_forward_ios_rounded,
            color: AppColors.accentOrange,
            size: 16.r,
          ),
        ],
      ),
    );
  }
}

/// Home screen: welcome header and counter card.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      appBar: AppBar(
        backgroundColor: KitColors.screen,
        surfaceTintColor: AppColors.transparent,
        title: Text(context.tr('home'), style: AppTextStyles.title),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsetsDirectional.only(
            top: AppSizes.space8.h,
            start: AppSizes.space16.w,
            end: AppSizes.space16.w,
            bottom: AppSizes.space24.h,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const WelcomeHeader(),
              SizedBox(height: AppSizes.space16.h),
              const CounterCard(),
              SizedBox(height: AppSizes.space12.h),
              _RoadsideBanner(),
            ],
          ),
        ),
      ),
    );
  }
}
