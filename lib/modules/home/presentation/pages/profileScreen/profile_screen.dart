import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/app_services.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/dtc_history_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import '../settingsScreen/settings_screen.dart'
    show SettingsHeader, SettingsSection;
import 'profile_avatar.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  // Only what the app actually knows is shown: the session user (the
  // backend has no profile endpoint beyond login/register), this device's
  // scan history, and nothing invented for the rest.
  final _session = AppServices.instance.session;
  int? _totalScans;

  @override
  void initState() {
    super.initState();
    _loadScanCount();
  }

  Future<void> _loadScanCount() async {
    try {
      await DtcHistoryService.instance.load();
    } catch (_) {
      // No stored history (or storage unavailable): count what is in memory.
    }
    if (!mounted) return;
    setState(() => _totalScans = DtcHistoryService.instance.entries.length);
  }

  bool _isBlank(String? value) => value == null || value.trim().isEmpty;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              SettingsHeader(
                title: context.tr('my_profile'),
                onBack: () => Navigator.pop(context),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 28.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildProfileCard(),
                      SizedBox(height: 24.h),
                      _buildStatsSection(),
                      SizedBox(height: 24.h),
                      _buildPersonalInfoSection(),
                      SizedBox(height: 24.h),
                      _buildVehiclesSection(),
                      SizedBox(height: 24.h),
                      _buildAchievementsSection(),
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

  Widget _buildProfileCard() {
    return KitCard(
      accent: AppColors.accentCyan,
      padding: EdgeInsets.fromLTRB(16.w, 22.h, 16.w, 16.h),
      child: Column(
        children: [
          // No "verified" badge: nothing in the app or backend verifies an
          // account.
          ProfileAvatar(size: 92.r, fontSize: 32.sp),
          SizedBox(height: 14.h),
          Text(
            _isBlank(_session.name)
                ? context.tr('profile_guest')
                : _session.name!,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.headline.copyWith(fontSize: 22.sp),
          ),
          SizedBox(height: 18.h),
          KitButton(
            label: context.tr('edit_profile'),
            icon: Icons.edit_outlined,
            variant: KitButtonVariant.ghost,
            compact: true,
            onPressed: () async {
              await Navigator.pushNamed(context, AppRoutes.editProfile);
              // Pick up edits saved on the edit screen.
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
    );
  }

  Widget _buildStatsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionLabel(context.tr('activity_stats')),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildStatItem(
                Icons.search_rounded,
                context.tr('total_scans'),
                _totalScans?.toString() ?? '—',
              ),
              SizedBox(width: 8.w),
              _buildStatItem(
                Icons.play_circle_outline_rounded,
                context.tr('videos_watched'),
                // Not tracked anywhere in the app yet.
                '—',
              ),
              SizedBox(width: 8.w),
              _buildStatItem(
                Icons.bookmark_border_rounded,
                context.tr('saved_codes'),
                // There is no "save code" feature yet.
                '—',
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// One stat tile: icon badge, big LTR number ('—' = not tracked, dimmed),
  /// caption.
  Widget _buildStatItem(IconData icon, String label, String value) {
    final tracked = value != '—';
    return Expanded(
      child: KitCard(
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 14.h),
        child: MergeSemantics(
          child: Column(
            children: [
              KitIconBadge(icon, size: 34),
              SizedBox(height: 8.h),
              Text(
                value,
                textDirection: TextDirection.ltr,
                style: AppTextStyles.headline.copyWith(
                  fontSize: 22.sp,
                  color: tracked ? AppColors.textLight : AppColors.textMuted,
                ),
              ),
              SizedBox(height: 2.h),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPersonalInfoSection() {
    return SettingsSection(
      title: context.tr('personal_information'),
      children: [
        _InfoRow(
          icon: Icons.mail_outline_rounded,
          label: context.tr('email'),
          value: _session.email,
          ltr: true,
        ),
        _InfoRow(
          icon: Icons.phone_iphone_rounded,
          label: context.tr('phone_short'),
          value: _session.phone,
          ltr: true,
        ),
        _InfoRow(
          icon: Icons.location_on_outlined,
          label: context.tr('location_label'),
          value: _session.location,
        ),
        // The login response carries no account creation date.
        _InfoRow(
          icon: Icons.calendar_today_outlined,
          label: context.tr('member_since'),
          value: null,
          missingKey: 'profile_not_available',
        ),
      ],
    );
  }

  /// No vehicle garage exists in the app (nothing stores the user's cars),
  /// so this explains where vehicle data comes from instead of listing
  /// placeholder cars.
  Widget _buildVehiclesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionLabel(context.tr('my_vehicles')),
        KitCard(
          child: Row(
            children: [
              const KitIconBadge(Icons.directions_car_outlined, bordered: true),
              SizedBox(width: 14.w),
              Expanded(
                child: Text(
                  context.tr('profile_no_vehicles'),
                  style: AppTextStyles.label.copyWith(
                    fontWeight: FontWeight.w400,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAchievementsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionLabel(context.tr('achievements')),
        // Tall enough for the icon + a two-line label at any text scale the
        // design size produces.
        SizedBox(
          height: 118.h,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              // Only "first scan" has real data behind it (scan history);
              // the others stay locked until the app tracks them.
              _buildAchievementBadge(
                Icons.emoji_events_outlined,
                context.tr('ach_first_scan'),
                (_totalScans ?? 0) > 0,
              ),
              _buildAchievementBadge(
                Icons.build_outlined,
                context.tr('ach_diy_master'),
                false,
              ),
              _buildAchievementBadge(
                Icons.ondemand_video_rounded,
                context.tr('ach_video_learner'),
                false,
              ),
              _buildAchievementBadge(
                Icons.star_outline_rounded,
                context.tr('ach_pro_user'),
                false,
              ),
              _buildAchievementBadge(
                Icons.directions_car_outlined,
                context.tr('ach_fleet_owner'),
                false,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAchievementBadge(IconData icon, String label, bool unlocked) {
    return Padding(
      padding: EdgeInsetsDirectional.only(end: 8.w),
      child: Semantics(
        label: label,
        value: context.tr(unlocked ? 'ach_earned' : 'ach_not_earned'),
        excludeSemantics: true,
        child: SizedBox(
          width: 88.w,
          child: KitCard(
            accent: unlocked ? AppColors.statusWarning : null,
            color: unlocked ? KitTone.warn.soft : null,
            padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 10.h),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Opacity(
                  opacity: unlocked ? 1.0 : 0.35,
                  child: KitIconBadge(
                    unlocked ? icon : Icons.lock_outline_rounded,
                    tone: unlocked ? KitTone.warn : KitTone.neutral,
                    size: 38,
                  ),
                ),
                SizedBox(height: 8.h),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.w600,
                    color: unlocked
                        ? AppColors.statusWarning
                        : AppColors.textSecondary,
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

/// Grey section caption above a card (same as the settings groups).
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 6.w, bottom: 8.h),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: AppTextStyles.label.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// A personal-info row: icon badge, grey caption, value. Empty values show
/// a dimmed localized placeholder ([missingKey]).
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.ltr = false,
    this.missingKey = 'profile_not_set',
  });

  final IconData icon;
  final String label;
  final String? value;

  /// Emails and phone numbers read left-to-right also in Arabic (so a
  /// leading "+" stays in front of the number).
  final bool ltr;
  final String missingKey;

  @override
  Widget build(BuildContext context) {
    final missing = value == null || value!.trim().isEmpty;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final valueStyle = AppTextStyles.body.copyWith(
      fontWeight: FontWeight.w600,
      height: 1.3,
      color: missing ? AppColors.textMuted : AppColors.textLight,
    );
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: 60.h),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(14.w, 11.h, 14.w, 11.h),
          child: Row(
            children: [
              KitIconBadge(icon, size: 38),
              SizedBox(width: 14.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    KitCaption(label),
                    SizedBox(height: 2.h),
                    if (missing)
                      Text(context.tr(missingKey), style: valueStyle)
                    else
                      Text(
                        value!,
                        textDirection: ltr ? TextDirection.ltr : null,
                        textAlign: ltr
                            ? (rtl ? TextAlign.right : TextAlign.left)
                            : TextAlign.start,
                        style: valueStyle,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
