import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/constants/constants.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/ui_kit/ui_kit.dart';
import '../../bloc/counter/counter_bloc.dart';

/// Card widget that displays the counter and increment/decrement actions.
class CounterCard extends StatelessWidget {
  const CounterCard({super.key});

  @override
  Widget build(BuildContext context) {
    return KitCard(
      padding: EdgeInsets.all(20.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KitCaption(context.tr('home_counter_label')),
          SizedBox(height: 4.h),
          Text(
            context.tr('home_counter_hint'),
            style: AppTextStyles.label.copyWith(
              fontWeight: FontWeight.w400,
              color: AppColors.textSecondary,
            ),
          ),
          SizedBox(height: 12.h),
          BlocBuilder<CounterBloc, CounterState>(
            builder: (context, state) => Text(
              '${state.count}',
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: AppTextStyles.display.copyWith(
                color: AppColors.accentCyan,
              ),
            ),
          ),
          SizedBox(height: 16.h),
          Row(
            children: [
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: KitButton(
                    label: context.tr('home_decrement'),
                    icon: Icons.remove_rounded,
                    variant: KitButtonVariant.raised,
                    compact: true,
                    onPressed: () => context.read<CounterBloc>().add(
                      const CounterDecrementPressed(),
                    ),
                  ),
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: KitButton(
                    label: context.tr('home_increment'),
                    icon: Icons.add_rounded,
                    compact: true,
                    onPressed: () => context.read<CounterBloc>().add(
                      const CounterIncrementPressed(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
