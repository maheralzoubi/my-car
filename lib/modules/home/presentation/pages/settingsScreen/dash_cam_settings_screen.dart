import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import 'settings_screen.dart'
    show SettingsHeader, SettingsSection, SettingsTile;

class DashCamSettingsScreen extends StatefulWidget {
  const DashCamSettingsScreen({super.key});

  @override
  State<DashCamSettingsScreen> createState() => _DashCamSettingsScreenState();
}

class _DashCamSettingsScreenState extends State<DashCamSettingsScreen> {
  bool _enabled = true;
  bool _loopRecording = true;
  bool _autoStart = false;
  bool _incidentDetection = true;
  String _videoQuality = '1080p HD';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              SettingsHeader(
                title: context.tr('dash_cam_settings'),
                onBack: () => Navigator.pop(context),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 28.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildStatusCard(),
                      SizedBox(height: 24.h),
                      SettingsSection(
                        title: context.tr('dashcam_section_recording'),
                        children: [
                          SettingsTile.toggle(
                            icon: Icons.videocam_outlined,
                            title: context.tr('dash_cam'),
                            subtitle: context.tr('dash_cam_sub'),
                            value: _enabled,
                            onChanged: (v) => setState(() => _enabled = v),
                          ),
                          SettingsTile.toggle(
                            icon: Icons.repeat_rounded,
                            title: context.tr('loop_recording'),
                            subtitle: context.tr('loop_recording_sub'),
                            value: _loopRecording,
                            onChanged: _enabled
                                ? (v) => setState(() => _loopRecording = v)
                                : null,
                          ),
                          SettingsTile.toggle(
                            icon: Icons.play_circle_outline_rounded,
                            title: context.tr('auto_start_recording'),
                            subtitle: context.tr('auto_start_sub'),
                            value: _autoStart,
                            onChanged: _enabled
                                ? (v) => setState(() => _autoStart = v)
                                : null,
                          ),
                        ],
                      ),
                      SizedBox(height: 24.h),
                      SettingsSection(
                        title: context.tr('dashcam_section_quality'),
                        children: [_buildQuality()],
                      ),
                      SizedBox(height: 24.h),
                      SettingsSection(
                        title: context.tr('dashcam_section_safety'),
                        children: [
                          SettingsTile.toggle(
                            icon: Icons.car_crash_outlined,
                            title: context.tr('incident_detection'),
                            subtitle: context.tr('incident_detection_sub'),
                            value: _incidentDetection,
                            onChanged: _enabled
                                ? (v) => setState(() => _incidentDetection = v)
                                : null,
                          ),
                        ],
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

  Widget _buildStatusCard() {
    return KitCard(
      accent: _enabled ? AppColors.accentCyan : null,
      child: Row(
        children: [
          KitIconBadge(
            _enabled ? Icons.videocam : Icons.videocam_off,
            tone: _enabled ? KitTone.cyan : KitTone.neutral,
            size: 52,
            bordered: _enabled,
          ),
          SizedBox(width: 14.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr(_enabled ? 'dashcam_active' : 'dashcam_disabled'),
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                    color: _enabled
                        ? AppColors.accentCyan
                        : AppColors.textSecondary,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  _enabled
                      ? '$_videoQuality · ${context.tr(_loopRecording ? 'dashcam_loop_on' : 'dashcam_loop_off')}'
                      : context.tr('dashcam_enable_hint'),
                  style: AppTextStyles.label.copyWith(
                    fontWeight: FontWeight.w400,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 8.w),
          // Glowing status dot, like the dashboard lamps: green = recording
          // is on, grey (no glow) = off.
          ExcludeSemantics(
            child: Container(
              width: 11.r,
              height: 11.r,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _enabled ? AppColors.statusOk : AppColors.textMuted,
                boxShadow: _enabled
                    ? [BoxShadow(color: AppColors.statusOk, blurRadius: 8.r)]
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Video quality: title row plus a choice pill per option. The options
  /// are hidden while the dash cam is off.
  Widget _buildQuality() {
    const options = ['720p', '1080p HD'];
    final disabled = !_enabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsTile(
          icon: Icons.high_quality_outlined,
          title: context.tr('video_quality'),
          subtitle: context.tr('video_quality_sub'),
          enabled: !disabled,
        ),
        if (!disabled)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(66.w, 0, 14.w, 14.h),
            child: Wrap(
              spacing: 8.w,
              runSpacing: 8.h,
              children: [
                for (final opt in options)
                  _QualityOption(
                    label: opt,
                    selected: opt == _videoQuality,
                    onTap: () => setState(() => _videoQuality = opt),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// One video-quality choice: cyan soft pill with a check when selected,
/// neutral when not. 44px tall touch target.
class _QualityOption extends StatelessWidget {
  const _QualityOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = selected ? KitTone.cyan : KitTone.neutral;
    final radius = BorderRadius.circular(999);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: tone.soft,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected
                ? AppColors.accentCyan.withValues(alpha: 0.45)
                : KitColors.line,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 64),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16.w),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    Icon(Icons.check_rounded, size: 16.r, color: tone.color),
                    SizedBox(width: 4.w),
                  ],
                  // Resolutions read left-to-right in Arabic too.
                  Text(
                    label,
                    textDirection: TextDirection.ltr,
                    style: AppTextStyles.label.copyWith(
                      fontWeight: FontWeight.w600,
                      color: selected ? tone.color : AppColors.textLight,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
