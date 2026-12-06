import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/app_services.dart';
import '../../../../../core/bloc/locale/locale_bloc.dart';
import '../../../../../core/bloc/locale/locale_event.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import '../profileScreen/profile_avatar.dart';
import 'app_settings_store.dart';
import 'dash_cam_settings_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Defaults until [_loadSettings] resolves; every change is persisted via
  // [AppSettingsStore]. Note: none of these is read by another feature yet
  // (AlertService always plays sound). There is no dark-mode row: the design
  // is dark-only, so a switch for it would do nothing.
  bool notifications = const AppSettings().notifications;
  bool autoScan = const AppSettings().autoScan;
  bool soundEffects = const AppSettings().soundEffects;
  String units = const AppSettings().units;

  AppSettingsStore get _store => AppServices.instance.settings;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final s = await _store.load();
    if (!mounted) return;
    setState(() {
      notifications = s.notifications;
      autoScan = s.autoScan;
      soundEffects = s.soundEffects;
      units = s.units;
    });
  }

  void _setToggle(String key, bool value, void Function(bool) apply) {
    setState(() => apply(value));
    _store.setBool(key, value);
  }

  /// Reflects the active app locale (not a stale local default).
  String get language => Localizations.localeOf(context).languageCode == 'ar'
      ? 'العربية'
      : 'English';

  /// Honest feedback for rows with nothing behind them yet.
  void _showSnack(String key) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.tr(key))));
  }

  void _onLanguageChanged(String value) {
    final locale = value == 'العربية' ? const Locale('ar') : const Locale('en');
    context.read<LocaleBloc>().add(ChangeLocale(locale));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              SettingsHeader(
                title: context.tr('settings_title'),
                onBack: () => Navigator.pop(context),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 28.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildProfileSection(),
                      SizedBox(height: 24.h),
                      _buildGeneralSettings(),
                      SizedBox(height: 24.h),
                      _buildPreferencesSettings(),
                      SizedBox(height: 24.h),
                      _buildAboutSection(),
                      SizedBox(height: 24.h),
                      _buildDangerZone(),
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

  Widget _buildProfileSection() {
    final session = AppServices.instance.session;
    void openProfile() => Navigator.pushNamed(context, AppRoutes.profile);
    return KitCard(
      accent: AppColors.accentCyan,
      onTap: openProfile,
      padding: EdgeInsetsDirectional.fromSTEB(16.w, 14.h, 8.w, 14.h),
      child: Row(
        children: [
          ProfileAvatar(size: 56.r, fontSize: 20.sp),
          SizedBox(width: 14.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session.name?.trim().isNotEmpty == true
                      ? session.name!
                      : context.tr('profile_guest'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.title.copyWith(
                    fontSize: 17.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  session.email?.trim().isNotEmpty == true
                      ? session.email!
                      : context.tr('profile_not_signed_in'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.label.copyWith(
                    fontWeight: FontWeight.w400,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 4.w),
          IconButton(
            tooltip: context.tr('edit_profile'),
            onPressed: openProfile,
            style: IconButton.styleFrom(
              backgroundColor: KitTone.cyan.soft,
              minimumSize: const Size(44, 44),
            ),
            icon: Icon(Icons.edit, color: AppColors.accentCyan, size: 20.r),
          ),
        ],
      ),
    );
  }

  Widget _buildGeneralSettings() {
    return SettingsSection(
      title: context.tr('general'),
      children: [
        SettingsTile.toggle(
          icon: Icons.notifications_none_rounded,
          title: context.tr('notifications'),
          subtitle: context.tr('notifications_sub'),
          value: notifications,
          onChanged: (v) => _setToggle(
            AppSettingsStore.notificationsKey,
            v,
            (v) => notifications = v,
          ),
        ),
        SettingsTile.toggle(
          icon: Icons.autorenew_rounded,
          title: context.tr('auto_scan'),
          subtitle: context.tr('auto_scan_sub'),
          value: autoScan,
          onChanged: (v) =>
              _setToggle(AppSettingsStore.autoScanKey, v, (v) => autoScan = v),
        ),
        SettingsTile.toggle(
          icon: Icons.volume_up_outlined,
          title: context.tr('sound_effects'),
          subtitle: context.tr('sound_effects_sub'),
          value: soundEffects,
          onChanged: (v) => _setToggle(
            AppSettingsStore.soundEffectsKey,
            v,
            (v) => soundEffects = v,
          ),
        ),
        SettingsTile.link(
          icon: Icons.videocam_outlined,
          title: context.tr('dash_cam'),
          subtitle: context.tr('dash_cam_settings_sub'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const DashCamSettingsScreen()),
          ),
        ),
        SettingsTile.link(
          icon: Icons.manage_search_rounded,
          title: context.tr('dtc_lookup'),
          subtitle: context.tr('dtc_lookup_sub'),
          onTap: () => Navigator.pushNamed(context, AppRoutes.dtcLookup),
        ),
      ],
    );
  }

  Widget _buildPreferencesSettings() {
    return SettingsSection(
      title: context.tr('preferences'),
      children: [
        _buildSettingSelector(
          Icons.language_rounded,
          context.tr('language'),
          language,
          ['English', 'العربية'],
          _onLanguageChanged,
        ),
        _buildSettingSelector(
          Icons.straighten_rounded,
          context.tr('units'),
          units,
          ['Metric', 'Imperial'],
          (v) {
            setState(() => units = v);
            _store.setUnits(v);
          },
          (v) =>
              context.tr(v == 'Imperial' ? 'units_imperial' : 'units_metric'),
        ),
        SettingsTile.link(
          icon: Icons.directions_car_outlined,
          title: context.tr('vehicle_profile'),
          subtitle: context.tr('vehicle_profile_sub'),
          // No vehicle garage exists yet (nothing stores the user's cars).
          onTap: () => _showSnack('vehicle_profile_unavailable'),
        ),
        SettingsTile.link(
          icon: Icons.shield_outlined,
          title: context.tr('data_privacy'),
          subtitle: context.tr('data_privacy_sub'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const _DataPrivacyPage()),
          ),
        ),
      ],
    );
  }

  Widget _buildAboutSection() {
    return SettingsSection(
      title: context.tr('about'),
      children: [
        // Information only: no tap, so no chevron or ripple.
        SettingsTile(
          icon: Icons.info_outline_rounded,
          title: context.tr('app_version'),
          trailing: const KitChip('v1.0.0'),
        ),
        SettingsTile.link(
          icon: Icons.description_outlined,
          title: context.tr('terms_of_service'),
          subtitle: context.tr('terms_sub'),
          onTap: () => _showSnack('terms_unavailable'),
        ),
        SettingsTile.link(
          icon: Icons.lock_outline_rounded,
          title: context.tr('privacy_policy'),
          subtitle: context.tr('privacy_sub'),
          onTap: () => _showSnack('privacy_policy_unavailable'),
        ),
        SettingsTile.link(
          icon: Icons.support_agent_rounded,
          title: context.tr('support'),
          subtitle: context.tr('support_sub'),
          // No support channel (email, URL, chat) is configured in the app.
          onTap: () => _showSnack('support_unavailable'),
        ),
      ],
    );
  }

  Widget _buildDangerZone() {
    return SettingsSection(
      title: context.tr('danger_zone'),
      accent: KitTone.crit.solid,
      color: KitTone.crit.soft,
      children: [
        SettingsTile(
          icon: Icons.logout,
          tone: KitTone.crit,
          title: context.tr('logout'),
          titleColor: KitTone.crit.color,
          trailing: SettingsChevron(color: KitTone.crit.color),
          onTap: _showLogoutDialog,
        ),
      ],
    );
  }

  Widget _buildSettingSelector(
    IconData icon,
    String title,
    String currentValue,
    List<String> options,
    void Function(String) onChanged, [
    String Function(String)? labelOf,
  ]) {
    // The whole row opens the picker (a larger target than the pill alone).
    return SettingsTile(
      icon: icon,
      title: title,
      trailing: _ValuePill(labelOf?.call(currentValue) ?? currentValue),
      onTap: () =>
          _showSelectorDialog(title, currentValue, options, onChanged, labelOf),
    );
  }

  void _showSelectorDialog(
    String title,
    String currentValue,
    List<String> options,
    void Function(String) onChanged, [
    String Function(String)? labelOf,
  ]) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: KitColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: const BorderSide(color: KitColors.line),
        ),
        title: Text(
          '${context.tr('select')} $title',
          style: AppTextStyles.title,
        ),
        contentPadding: EdgeInsets.fromLTRB(12.w, 12.h, 12.w, 16.h),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: options.map((option) {
            final selected = option == currentValue;
            return Padding(
              padding: EdgeInsets.only(bottom: 6.h),
              child: ListTile(
                selected: selected,
                selectedTileColor: KitTone.cyan.soft,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14.r),
                ),
                title: Text(
                  labelOf?.call(option) ?? option,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected
                        ? AppColors.accentCyan
                        : AppColors.textLight,
                  ),
                ),
                trailing: selected
                    ? const Icon(Icons.check, color: AppColors.accentCyan)
                    : null,
                onTap: () {
                  onChanged(option);
                  Navigator.pop(context);
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  /// Clears the session (socket, token, cached profile, per-account prefs)
  /// and returns to the auth screen with nothing left to go "back" to.
  Future<void> _logout() async {
    final navigator = Navigator.of(context);
    try {
      await AppServices.instance.logout();
    } catch (_) {
      // The in-memory token is already gone (Session.clear drops it before
      // touching storage), so leaving is still correct.
    }
    navigator.pushNamedAndRemoveUntil(AppRoutes.auth, (_) => false);
  }

  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: KitColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: const BorderSide(color: KitColors.line),
        ),
        icon: const KitIconBadge(
          Icons.logout_rounded,
          tone: KitTone.crit,
          size: 48,
        ),
        title: Text(ctx.tr('logout_confirm'), style: AppTextStyles.title),
        content: Text(
          ctx.tr('logout_confirm_msg'),
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
        actionsPadding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
        actions: [
          KitButton(
            label: ctx.tr('cancel'),
            variant: KitButtonVariant.raised,
            compact: true,
            expand: false,
            onPressed: () => Navigator.pop(ctx),
          ),
          SizedBox(
            height: 42.h,
            child: FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _logout();
              },
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.statusCritical,
                foregroundColor: AppColors.white,
                padding: EdgeInsets.symmetric(horizontal: 18.w),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18.r),
                ),
                textStyle: AppTextStyles.body.copyWith(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(ctx.tr('logout')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Current value of a picker row: a soft cyan pill with a dropdown caret.
class _ValuePill extends StatelessWidget {
  const _ValuePill(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minHeight: 34.r),
      padding: EdgeInsetsDirectional.fromSTEB(12.w, 4.h, 6.w, 4.h),
      decoration: BoxDecoration(
        color: KitTone.cyan.soft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.accentCyan.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: AppTextStyles.label.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.accentCyan,
            ),
          ),
          SizedBox(width: 2.w),
          Icon(
            Icons.expand_more_rounded,
            color: AppColors.accentCyan,
            size: 18.r,
          ),
        ],
      ),
    );
  }
}

// ── Shared settings pieces (also used by DashCamSettingsScreen) ───────────

/// Screen header of the settings pages: cyan back arrow (44px+ target, with
/// a tooltip) and a bold title.
class SettingsHeader extends StatelessWidget {
  const SettingsHeader({super.key, required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(6.w, 8.h, 16.w, 10.h),
      child: Row(
        children: [
          IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: onBack,
            icon: Icon(
              Icons.arrow_back,
              color: AppColors.accentCyan,
              size: 24.r,
            ),
          ),
          SizedBox(width: 2.w),
          Expanded(child: KitHeader(title)),
        ],
      ),
    );
  }
}

/// A titled group of [SettingsTile]s in one [KitCard], split by hairlines.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.children,
    this.accent,
    this.color,
  });

  final String title;
  final List<Widget> children;
  final Color? accent;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(start: 6.w, bottom: 8.h),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: AppTextStyles.label.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ),
        KitCard(
          padding: EdgeInsets.zero,
          accent: accent,
          color: color,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 66.w,
                    color: KitColors.line,
                  ),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Direction-aware "opens something" chevron.
class SettingsChevron extends StatelessWidget {
  const SettingsChevron({super.key, this.color = AppColors.textSecondary});

  final Color color;

  @override
  Widget build(BuildContext context) =>
      Icon(Icons.chevron_right_rounded, color: color, size: 22.r);
}

/// One settings row: line-icon badge, title, optional subtitle and a
/// trailing control. The whole row is the tap target (min 60px tall).
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.tone = KitTone.cyan,
    this.titleColor,
    this.enabled = true,
    this.toggled,
  });

  /// A row that opens another page / shows a message.
  factory SettingsTile.link({
    Key? key,
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) => SettingsTile(
    key: key,
    icon: icon,
    title: title,
    subtitle: subtitle,
    trailing: const SettingsChevron(),
    onTap: onTap,
  );

  /// A row with an on/off switch; tapping anywhere on it flips the value.
  /// [onChanged] null = disabled (dimmed, ignores taps).
  factory SettingsTile.toggle({
    Key? key,
    required IconData icon,
    required String title,
    String? subtitle,
    required bool value,
    required void Function(bool)? onChanged,
  }) => SettingsTile(
    key: key,
    icon: icon,
    title: title,
    subtitle: subtitle,
    // The row itself dims when disabled; the switch stays at full opacity
    // inside it so it is not dimmed twice.
    trailing: SettingsSwitch(value: value),
    onTap: onChanged == null ? null : () => onChanged(!value),
    enabled: onChanged != null,
    toggled: value,
  );

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final KitTone tone;
  final Color? titleColor;
  final bool enabled;

  /// Switch state for assistive tech (null = not a switch row).
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    Widget row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: 60.h),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(14.w, 11.h, 12.w, 11.h),
        child: Row(
          children: [
            KitIconBadge(
              icon,
              tone: enabled ? tone : KitTone.neutral,
              size: 38,
            ),
            SizedBox(width: 14.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                      color: titleColor ?? AppColors.textLight,
                    ),
                  ),
                  if (subtitle != null) ...[
                    SizedBox(height: 2.h),
                    Text(
                      subtitle!,
                      style: AppTextStyles.label.copyWith(
                        fontWeight: FontWeight.w400,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[SizedBox(width: 10.w), trailing!],
          ],
        ),
      ),
    );
    if (onTap != null || !enabled) {
      row = InkWell(onTap: enabled ? onTap : null, child: row);
    }
    if (!enabled) row = Opacity(opacity: 0.45, child: row);
    return MergeSemantics(
      child: Semantics(
        button: onTap != null && toggled == null,
        toggled: toggled,
        enabled: onTap != null || toggled != null ? enabled : null,
        child: row,
      ),
    );
  }
}

/// The app's one switch ([KitSwitch]): cyan track with a white knob when
/// on, a raised grey track when off. Purely visual: the enclosing
/// [SettingsTile] (or card) handles taps and announces the toggled state.
class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({super.key, required this.value, this.enabled = true});

  final bool value;
  final bool enabled;

  @override
  Widget build(BuildContext context) =>
      KitSwitch(value: value, enabled: enabled);
}

/// A plain summary of what this version of the app keeps on the device and
/// what it sends off it — derived from the code (Session, AppSettingsStore,
/// DtcHistoryService, MaintenanceService, ProfilePhotoStore, DtcRepository,
/// the auth and roadside repositories). Keep it in sync when that changes.
class _DataPrivacyPage extends StatelessWidget {
  const _DataPrivacyPage();

  static const _sections = [
    (Icons.lock_outline_rounded, 'dp_secure_title', 'dp_secure_body'),
    (Icons.phone_android_rounded, 'dp_local_title', 'dp_local_body'),
    (Icons.cloud_outlined, 'dp_server_title', 'dp_server_body'),
    (Icons.travel_explore_rounded, 'dp_lookup_title', 'dp_lookup_body'),
    (Icons.logout_rounded, 'dp_signout_title', 'dp_signout_body'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsetsDirectional.fromSTEB(6.w, 8.h, 16.w, 10.h),
                child: Row(
                  children: [
                    const BackButton(color: AppColors.accentCyan),
                    SizedBox(width: 2.w),
                    Expanded(child: KitHeader(context.tr('data_privacy'))),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 24.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      KitCard(
                        accent: AppColors.accentCyan,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const KitIconBadge(
                              Icons.shield_outlined,
                              bordered: true,
                            ),
                            SizedBox(width: 14.w),
                            Expanded(
                              child: Text(
                                context.tr('dp_intro'),
                                style: AppTextStyles.body.copyWith(
                                  fontSize: 14.sp,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: 12.h),
                      for (final (icon, title, body) in _sections) ...[
                        _buildSection(context, icon, title, body),
                        SizedBox(height: 10.h),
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

  Widget _buildSection(
    BuildContext context,
    IconData icon,
    String titleKey,
    String bodyKey,
  ) {
    return KitCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KitIconBadge(icon, size: 38),
          SizedBox(width: 14.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    context.tr(titleKey),
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SizedBox(height: 4.h),
                Text(
                  context.tr(bodyKey),
                  style: AppTextStyles.label.copyWith(
                    fontWeight: FontWeight.w400,
                    height: 1.55,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
