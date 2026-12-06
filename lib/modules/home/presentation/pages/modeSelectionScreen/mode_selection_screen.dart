import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

/// "What do you need today?" — picks the diagnostics or roadside flow.
/// Root route: back asks before closing the app.
class ModeSelectionScreen extends StatefulWidget {
  const ModeSelectionScreen({super.key});

  @override
  State<ModeSelectionScreen> createState() => _ModeSelectionScreenState();
}

class _ModeSelectionScreenState extends State<ModeSelectionScreen>
    with SingleTickerProviderStateMixin {
  // One calm entrance: title, then the two cards, then the footnote.
  late final AnimationController _entranceCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();

  Animation<double> _step(double begin, double end) => CurvedAnimation(
    parent: _entranceCtrl,
    curve: Interval(begin, end, curve: Curves.easeOutCubic),
  );

  @override
  void dispose() {
    _entranceCtrl.dispose();
    super.dispose();
  }

  Future<bool> _onWillPop() async {
    final exitApp = context.tr('exit_app');
    final exitConfirm = context.tr('exit_app_confirm');
    final cancel = context.tr('cancel');
    final exit = context.tr('exit');
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: KitColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: const BorderSide(color: KitColors.line),
        ),
        title: Text(exitApp, style: AppTextStyles.title),
        content: Text(
          exitConfirm,
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              cancel,
              style: AppTextStyles.label.copyWith(
                color: AppColors.accentCyan,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              exit,
              style: AppTextStyles.label.copyWith(
                color: AppColors.accentOrange,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    return shouldExit ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldExit = await _onWillPop();
        if (shouldExit) {
          // This is the root route (reached via pushReplacementNamed), so
          // Navigator.pop() would be a no-op: close the app instead. iOS
          // ignores this by design (apps may not quit themselves), and there
          // is no system back gesture on a root route there anyway.
          await SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: KitColors.screen,
        body: KitBackground(
          navy: true,
          child: SafeArea(
            // Centered on tall phones, scrolls on short ones / large text.
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: 20.w,
                  vertical: 24.h,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 48.h).clamp(
                      0,
                      double.infinity,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Entrance(
                        animation: _step(0, 0.5),
                        child: Semantics(
                          header: true,
                          child: Text(
                            context.tr('what_do_you_need'),
                            textAlign: TextAlign.center,
                            style: AppTextStyles.headline,
                          ),
                        ),
                      ),
                      SizedBox(height: 24.h),
                      _Entrance(
                        animation: _step(0.15, 0.7),
                        child: _ModeCard(
                          tone: KitTone.cyan,
                          icon: Icons.speed_rounded,
                          tag: 'OBD-II',
                          tagIcon: Icons.bluetooth_rounded,
                          title: context.tr('car_diagnostics'),
                          description: context.tr('car_diagnostics_sub'),
                          features: [
                            context.tr('live_engine_data'),
                            context.tr('fault_code_scanner'),
                            context.tr('performance_metrics'),
                          ],
                          buttonLabel: context.tr('connect_bluetooth'),
                          buttonIcon: Icons.bluetooth_searching_rounded,
                          variant: KitButtonVariant.cyan,
                          onSelected: () => Navigator.pushNamed(
                            context,
                            AppRoutes.dashboard,
                          ),
                        ),
                      ),
                      SizedBox(height: 14.h),
                      _Entrance(
                        animation: _step(0.3, 0.85),
                        child: _ModeCard(
                          tone: KitTone.orange,
                          icon: Icons.local_shipping_outlined,
                          tag: '24/7',
                          tagIcon: Icons.schedule_rounded,
                          title: context.tr('roadside_assistance'),
                          description: context.tr('roadside_assistance_sub'),
                          features: [
                            context.tr('towing_service'),
                            context.tr('battery_tire_repair'),
                            context.tr('fuel_delivery'),
                          ],
                          buttonLabel: context.tr('request_help'),
                          buttonIcon: Icons.support_agent_rounded,
                          variant: KitButtonVariant.orange,
                          onSelected: () => Navigator.pushNamed(
                            context,
                            AppRoutes.roadside,
                          ),
                        ),
                      ),
                      SizedBox(height: 18.h),
                      _Entrance(
                        animation: _step(0.5, 1),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.swap_horiz_rounded,
                              size: 16.r,
                              color: AppColors.textSecondary,
                            ),
                            SizedBox(width: 6.w),
                            Flexible(
                              child: Text(
                                context.tr('switch_services'),
                                textAlign: TextAlign.center,
                                style: AppTextStyles.caption.copyWith(
                                  fontSize: 12.sp,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades a section in while lifting it slightly.
class _Entrance extends StatelessWidget {
  const _Entrance({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: animation,
    child: SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 0.08),
        end: Offset.zero,
      ).animate(animation),
      child: child,
    ),
  );
}

// ── Mode card ────────────────────────────────────────────────────────────────

/// The design's ".mode" card: soft accent fill and border, icon + title,
/// description, what the service covers, and a full-width action button.
/// The whole card and the button lead to the same place.
class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.tone,
    required this.icon,
    required this.tag,
    required this.tagIcon,
    required this.title,
    required this.description,
    required this.features,
    required this.buttonLabel,
    required this.buttonIcon,
    required this.variant,
    required this.onSelected,
  });

  final KitTone tone;
  final IconData icon;
  final String tag;
  final IconData tagIcon;
  final String title;
  final String description;
  final List<String> features;
  final String buttonLabel;
  final IconData buttonIcon;
  final KitButtonVariant variant;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final accent = tone.solid;
    return KitCard(
      accent: accent,
      color: accent.withValues(alpha: 0.07),
      onTap: onSelected,
      padding: EdgeInsets.all(16.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KitIconBadge(icon, tone: tone, size: 44, bordered: true),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.title.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 4.h),
                    // "OBD-II" / "24/7" always read left-to-right.
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: KitChip(tag, tone: tone, icon: tagIcon),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          Text(
            description,
            style: AppTextStyles.label.copyWith(
              fontWeight: FontWeight.w400,
              height: 1.55,
              color: AppColors.textSecondary,
            ),
          ),
          SizedBox(height: 10.h),
          for (final f in features)
            Padding(
              padding: EdgeInsets.only(bottom: 4.h),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: 2.h),
                    child: Icon(
                      Icons.check_rounded,
                      size: 14.r,
                      color: tone.color,
                    ),
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: Text(
                      f,
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12.sp,
                        color: AppColors.textLight.withValues(alpha: 0.8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          SizedBox(height: 12.h),
          // KitButton's height scales with the screen (.h); keep a 44 px
          // touch target on short phones.
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: KitButton(
              label: buttonLabel,
              icon: buttonIcon,
              variant: variant,
              compact: true,
              onPressed: onSelected,
            ),
          ),
        ],
      ),
    );
  }
}
