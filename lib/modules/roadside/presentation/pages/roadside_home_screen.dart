import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/ui_kit/ui_kit.dart';
import '../../data/models/service_type.dart';
import '../bloc/roadside_bloc.dart';
import '../bloc/roadside_event.dart';
import '../bloc/roadside_state.dart';
import '../widgets/roadside_ui.dart';
import 'location_picker_screen.dart';
import 'request_history_screen.dart';

class RoadsideHomeScreen extends StatelessWidget {
  const RoadsideHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocListener<RoadsideBloc, RoadsideState>(
      listener: (context, state) {
        // Only while this screen is on top: the bloc keeps emitting
        // locationPicker states (a repeated tap, a failed price estimate)
        // after the picker is already open.
        if (state.phase == RoadsidePhase.locationPicker &&
            (ModalRoute.of(context)?.isCurrent ?? true)) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const LocationPickerScreen()),
          );
        }
      },
      child: Scaffold(
        backgroundColor: KitColors.screen,
        body: KitBackground(
          navy: true,
          child: SafeArea(
            bottom: false,
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: _TopBar()),
                SliverToBoxAdapter(child: _Header()),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16.w, 18.h, 16.w, 32.h),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 10.w,
                      mainAxisSpacing: 10.h,
                      mainAxisExtent: 128.h,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) =>
                          _ServiceTile(serviceType: ServiceType.values[i]),
                      childCount: ServiceType.values.length,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Back (when pushed) and request history.
class _TopBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 0),
      child: Row(
        children: [
          if (canPop) const RoadsideBackButton(),
          const Spacer(),
          RoadsideSquareButton(
            icon: Icons.history_rounded,
            tooltip: context.tr('request_history_title'),
            tone: KitTone.cyan,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const RequestHistoryScreen()),
            ),
          ),
        ],
      ),
    );
  }
}

/// Centered title + subtitle and the neutral info chips.
class _Header extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 20.w),
      child: Column(
        children: [
          SizedBox(height: 4.h),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const KitIconBadge(
                Icons.car_repair,
                tone: KitTone.orange,
                size: 34,
              ),
              SizedBox(width: 10.w),
              Flexible(
                child: Semantics(
                  header: true,
                  child: Text(
                    context.tr('roadside_assistance'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.headline.copyWith(fontSize: 22.sp),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 6.h),
          Text(
            context.tr('select_service_needed'),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.label.copyWith(
              fontWeight: FontWeight.w400,
              color: AppColors.textSecondary,
            ),
          ),
          SizedBox(height: 14.h),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6.w,
            runSpacing: 6.h,
            children: [
              KitChip(context.tr('avg_15_min'), icon: Icons.schedule_rounded),
              KitChip(
                context.tr('certified_drivers'),
                icon: Icons.verified_outlined,
              ),
              KitChip(
                context.tr('rating_48'),
                icon: Icons.star_outline_rounded,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One service: orange line icon, name and starting price.
class _ServiceTile extends StatelessWidget {
  final ServiceType serviceType;

  const _ServiceTile({required this.serviceType});

  @override
  Widget build(BuildContext context) {
    final name = serviceType.localizedLabel(context);
    final from = trArgs(context, 'rs_from_price', {
      'price': roadsideMoney(serviceType.basePrice),
    });
    return Tooltip(
      message: serviceType.localizedDescription(context),
      child: KitCard(
        onTap: () =>
            context.read<RoadsideBloc>().add(SelectService(serviceType)),
        padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 12.h),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(serviceType.icon, color: AppColors.accentOrange, size: 28.r),
            SizedBox(height: 10.h),
            Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.label.copyWith(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: AppColors.textLight,
              ),
            ),
            SizedBox(height: 4.h),
            Text(
              from,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption,
            ),
          ],
        ),
      ),
    );
  }
}
