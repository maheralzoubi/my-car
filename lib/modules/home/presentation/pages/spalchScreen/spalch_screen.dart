import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/app_services.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  // Leaving the splash waits for the 5 s intro AND the saved session; if the
  // session is still loading after the intro, wait at most 3 s more. Both
  // timers are cancelled in dispose().
  Timer? _introTimer;
  Timer? _capTimer;
  bool _introDone = false;
  bool _servicesReady = false;
  bool _left = false;

  /// Goes to the app when already signed in, otherwise to sign-in.
  void _leave() {
    if (!mounted || _left) return;
    _left = true;
    _capTimer?.cancel();
    final isLoggedIn = AppServices.instance.session.isLoggedIn;
    Navigator.pushReplacementNamed(
      context,
      isLoggedIn ? AppRoutes.modeSelection : AppRoutes.auth,
    );
  }

  // Visuals only: logo fade/scale, then wordmark + progress, plus a slow
  // glow and an indeterminate progress sweep.
  late AnimationController _logoController;
  late AnimationController _titleController;
  late AnimationController _loadingController;
  late AnimationController _glowController;

  late Animation<double> _logoScale;
  late Animation<double> _logoOpacity;
  late Animation<Offset> _titleSlide;
  late Animation<double> _titleOpacity;

  @override
  void initState() {
    super.initState();

    _logoController = AnimationController(
      duration: const Duration(milliseconds: 900),
      vsync: this,
    );
    _logoScale = Tween<double>(begin: 0.82, end: 1.0).animate(
      CurvedAnimation(parent: _logoController, curve: Curves.easeOutBack),
    );
    _logoOpacity = CurvedAnimation(
      parent: _logoController,
      curve: const Interval(0.0, 0.6, curve: Curves.easeOut),
    );

    _titleController = AnimationController(
      duration: const Duration(milliseconds: 700),
      vsync: this,
    );
    _titleSlide = Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _titleController, curve: Curves.easeOutCubic),
    );
    _titleOpacity = CurvedAnimation(
      parent: _titleController,
      curve: Curves.easeOut,
    );

    _loadingController = AnimationController(
      duration: const Duration(milliseconds: 1600),
      vsync: this,
    )..repeat();

    _glowController = AnimationController(
      duration: const Duration(seconds: 4),
      vsync: this,
    )..repeat(reverse: true);

    // Start animations
    _startAnimations();

    // Leave after the 5 s intro AND once the saved session has loaded

    // (main() no longer waits for it before drawing). Only observe:

    // main() starts the loading (AppServices.start).

    AppServices.instance.session.loaded.then((_) {

      _servicesReady = true;

      if (_introDone) _leave();

    });

    _introTimer = Timer(const Duration(seconds: 5), () {

      _introDone = true;

      if (_servicesReady || AppServices.instance.session.isLoaded) {

        _leave();

      } else {

        // A stuck storage read must never trap the user here.

        _capTimer = Timer(const Duration(seconds: 3), _leave);

      }

    });
  }


  void _startAnimations() async {
    // The screen can be disposed during either delay (e.g. app backgrounded
    // and route replaced); a disposed controller throws on forward().
    await Future.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    _logoController.forward();

    await Future.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    _titleController.forward();
  }

  @override
  void dispose() {
    _introTimer?.cancel();
    _capTimer?.cancel();
    _logoController.dispose();
    _titleController.dispose();
    _loadingController.dispose();
    _glowController.dispose();
    super.dispose();
  }

  bool get _isArabic => Localizations.localeOf(context).languageCode == 'ar';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        navy: true,
        child: SafeArea(
          child: Center(
            // Scaled down to fit when the screen is shorter than the
            // portrait design (e.g. a phone in landscape).
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 24.w),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildLogo(),
                    SizedBox(height: 4.h),
                    _buildTitle(),
                    SizedBox(height: 48.h),
                    _buildLoadingIndicator(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Cyan app mark on a soft glow that breathes slowly.
  Widget _buildLogo() {
    final size = 104.r;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size * 1.9,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedBuilder(
              animation: _glowController,
              builder: (context, _) => Container(
                width: size * 1.9,
                height: size * 1.9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppColors.accentCyan.withValues(
                        alpha: 0.10 + 0.08 * _glowController.value,
                      ),
                      AppColors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            FadeTransition(
              opacity: _logoOpacity,
              child: ScaleTransition(
                scale: _logoScale,
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    color: KitColors.card,
                    borderRadius: BorderRadius.circular(30.r),
                    border: Border.all(
                      color: AppColors.accentCyan.withValues(alpha: 0.35),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.accentCyan.withValues(alpha: 0.18),
                        blurRadius: 32.r,
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.directions_car_filled_rounded,
                    size: 54.r,
                    color: AppColors.accentCyan,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTitle() {
    return SlideTransition(
      position: _titleSlide,
      child: FadeTransition(
        opacity: _titleOpacity,
        child: Column(
          children: [
            Text(
              'CARDIAG',
              textDirection: TextDirection.ltr,
              style: AppTextStyles.display.copyWith(
                fontSize: 40.sp,
                fontWeight: FontWeight.w800,
                letterSpacing: 4,
                color: AppColors.accentCyan,
              ),
            ),
            SizedBox(height: 8.h),
            Text(
              context.tr('splash_tagline'),
              textAlign: TextAlign.center,
              style: AppTextStyles.label.copyWith(
                fontSize: 14.sp,
                color: AppColors.textSecondary,
                // Letter spacing breaks Arabic glyph joining.
                letterSpacing: _isArabic ? 0 : 3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Thin track with a cyan segment sweeping across it, then the status.
  Widget _buildLoadingIndicator() {
    final width = 180.w;
    final segment = 56.w;
    return FadeTransition(
      opacity: _titleOpacity,
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(3.r),
            child: SizedBox(
              width: width,
              height: 4.h,
              child: Stack(
                children: [
                  const Positioned.fill(
                    child: ColoredBox(color: Color(0x14FFFFFF)), // white 8%
                  ),
                  AnimatedBuilder(
                    animation: _loadingController,
                    builder: (context, _) {
                      final t = Curves.easeInOut.transform(
                        _loadingController.value,
                      );
                      return Positioned(
                        // Sweeps in the reading direction.
                        left: _isArabic
                            ? null
                            : -segment + (width + segment) * t,
                        right: _isArabic
                            ? -segment + (width + segment) * t
                            : null,
                        top: 0,
                        bottom: 0,
                        width: segment,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppColors.accentCyan,
                            borderRadius: BorderRadius.circular(3.r),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 14.h),
          Text(
            context.tr('splash_initializing'),
            style: AppTextStyles.caption.copyWith(
              fontSize: 12.sp,
              letterSpacing: _isArabic ? 0 : 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
