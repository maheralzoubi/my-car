import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/ui_kit/ui_kit.dart';
import '../../data/models/service_request.dart';
import '../../data/models/service_type.dart';
import '../bloc/roadside_bloc.dart';
import '../widgets/roadside_ui.dart';

class RequestHistoryScreen extends StatefulWidget {
  const RequestHistoryScreen({super.key});

  @override
  State<RequestHistoryScreen> createState() => _RequestHistoryScreenState();
}

class _RequestHistoryScreenState extends State<RequestHistoryScreen> {
  late Future<List<ServiceRequest>> _historyFuture;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // Same repository as the request flow (the live backend), not the
  // RoadsideService mock.
  void _load() {
    _historyFuture = context.read<RoadsideBloc>().repository.getHistory();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        navy: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              RoadsideTopBar(title: context.tr('request_history_title')),
              Expanded(
                child: FutureBuilder<List<ServiceRequest>>(
                  future: _historyFuture,
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: CircularProgressIndicator(
                          color: AppColors.accentOrange,
                        ),
                      );
                    }
                    if (snap.hasError) {
                      return _Message(
                        icon: Icons.cloud_off_rounded,
                        tone: KitTone.crit,
                        text: context.tr('rs_history_error'),
                        action: KitButton(
                          label: context.tr('rs_retry'),
                          variant: KitButtonVariant.ghost,
                          icon: Icons.refresh_rounded,
                          expand: false,
                          compact: true,
                          onPressed: () => setState(_load),
                        ),
                      );
                    }
                    final items = snap.data ?? [];
                    if (items.isEmpty) {
                      return _Message(
                        icon: Icons.history_rounded,
                        tone: KitTone.neutral,
                        text: context.tr('no_requests_yet'),
                      );
                    }
                    return ListView.separated(
                      padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 32.h),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => SizedBox(height: 10.h),
                      itemBuilder: (_, i) => _HistoryCard(request: items[i]),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Empty / error state: big icon badge, text, optional action.
class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.tone,
    required this.text,
    this.action,
  });

  final IconData icon;
  final KitTone tone;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 32.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KitIconBadge(icon, tone: tone, size: 72),
            SizedBox(height: 16.h),
            Text(
              text,
              textAlign: TextAlign.center,
              style: AppTextStyles.body.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            if (action != null) ...[SizedBox(height: 16.h), action!],
          ],
        ),
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final ServiceRequest request;
  const _HistoryCard({required this.request});

  KitTone get _tone => switch (request.status) {
    RequestStatus.completed => KitTone.ok,
    RequestStatus.cancelled => KitTone.crit,
    _ => KitTone.cyan,
  };

  String get _statusKey => switch (request.status) {
    RequestStatus.completed => 'rs_history_completed',
    RequestStatus.cancelled => 'rs_history_cancelled',
    _ => 'rs_history_in_progress',
  };

  @override
  Widget build(BuildContext context) {
    return KitCard(
      padding: EdgeInsets.all(14.r),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KitIconBadge(
            request.serviceType.icon,
            tone: KitTone.orange,
            size: 44,
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  request.serviceType.localizedLabel(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.label.copyWith(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  request.customerAddress,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                ),
                SizedBox(height: 4.h),
                Text(
                  roadsideDateTime(
                    request.createdAt,
                    Localizations.localeOf(context),
                  ),
                  textDirection: TextDirection.ltr,
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 8.w),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              KitChip(context.tr(_statusKey), tone: _tone),
              SizedBox(height: 8.h),
              Text(
                roadsideMoney(request.displayPrice),
                textDirection: TextDirection.ltr,
                style: AppTextStyles.headline.copyWith(fontSize: 16.sp),
              ),
              if (request.rating != null) ...[
                SizedBox(height: 4.h),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.star_rounded,
                      color: AppColors.statusWarning,
                      size: 13.r,
                    ),
                    SizedBox(width: 2.w),
                    Text(
                      '${request.rating}',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.statusWarning,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
