import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/app_services.dart';
import '../../../../../core/auth/api_auth_repository.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/network/api_exception.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _loginFormKey = GlobalKey<FormState>();
  final _signupFormKey = GlobalKey<FormState>();

  // Controllers
  final TextEditingController _loginEmailController = TextEditingController();
  final TextEditingController _loginPasswordController =
      TextEditingController();
  final TextEditingController _signupNameController = TextEditingController();
  final TextEditingController _signupEmailController = TextEditingController();
  final TextEditingController _signupPhoneController = TextEditingController();
  final TextEditingController _signupPasswordController =
      TextEditingController();
  final TextEditingController _signupConfirmPasswordController =
      TextEditingController();

  bool _isLoginPasswordVisible = false;
  bool _isSignupPasswordVisible = false;
  bool _isSignupConfirmPasswordVisible = false;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _loginEmailController.dispose();
    _loginPasswordController.dispose();
    _signupNameController.dispose();
    _signupEmailController.dispose();
    _signupPhoneController.dispose();
    _signupPasswordController.dispose();
    _signupConfirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_loginFormKey.currentState!.validate()) return;
    setState(() => _isSubmitting = true);
    try {
      await AppServices.instance.authRepository.login(
        _loginEmailController.text.trim(),
        _loginPasswordController.text,
      );
      AppServices.instance.socketClient.connect();
      unawaited(AppServices.instance.registerPushNotifications());
      if (mounted) {
        Navigator.pushReplacementNamed(context, AppRoutes.modeSelection);
      }
    } on ApiException catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _handleSignup() async {
    if (!_signupFormKey.currentState!.validate()) return;
    setState(() => _isSubmitting = true);
    try {
      await AppServices.instance.authRepository.register(
        email: _signupEmailController.text.trim(),
        password: _signupPasswordController.text,
        name: _signupNameController.text.trim(),
        phone: _signupPhoneController.text.trim(),
      );
      AppServices.instance.socketClient.connect();
      unawaited(AppServices.instance.registerPushNotifications());
      if (mounted) {
        Navigator.pushReplacementNamed(context, AppRoutes.modeSelection);
      }
    } on ApiException catch (e) {
      _showError(e);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// Server-provided messages are shown as sent; transport and generic
  /// failures carry a localization key instead of fixed English.
  String _errorText(ApiException e) =>
      e is AuthException ? context.tr(e.l10nKey) : e.message;

  /// The backend has no password-reset endpoint (only /auth/login and
  /// /auth/register), so this explains how to recover instead of faking a
  /// reset email.
  void _showForgotPassword() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: KitColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: const BorderSide(color: KitColors.line),
        ),
        icon: const KitIconBadge(Icons.lock_reset_rounded),
        title: Text(ctx.tr('forgot_password_title'), style: AppTextStyles.title),
        content: Text(
          ctx.tr('forgot_password_unavailable'),
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              ctx.tr('ok'),
              style: AppTextStyles.label.copyWith(
                color: AppColors.accentCyan,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showError(ApiException error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error_outline_rounded, color: AppColors.white),
            SizedBox(width: 10.w),
            Expanded(
              child: Text(
                _errorText(error),
                style: AppTextStyles.label.copyWith(color: AppColors.white),
              ),
            ),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14.r)),
        backgroundColor: AppColors.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        navy: true,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 24.h),
            child: Column(
              children: [
                _buildLogo(),
                SizedBox(height: 32.h),
                _buildTabBar(),
                SizedBox(height: 24.h),
                _buildTabContent(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// App mark, wordmark and tagline (same look as the splash).
  Widget _buildLogo() {
    return Column(
      children: [
        ExcludeSemantics(
          child: Container(
            width: 72.r,
            height: 72.r,
            decoration: BoxDecoration(
              color: KitColors.card,
              borderRadius: BorderRadius.circular(22.r),
              border: Border.all(
                color: AppColors.accentCyan.withValues(alpha: 0.35),
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.accentCyan.withValues(alpha: 0.16),
                  blurRadius: 28.r,
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.directions_car_filled_rounded,
              size: 38.r,
              color: AppColors.accentCyan,
            ),
          ),
        ),
        SizedBox(height: 16.h),
        Text(
          'CARDIAG',
          textDirection: TextDirection.ltr,
          style: AppTextStyles.display.copyWith(
            fontSize: 30.sp,
            fontWeight: FontWeight.w800,
            letterSpacing: 3,
            color: AppColors.accentCyan,
          ),
        ),
        SizedBox(height: 6.h),
        Text(
          context.tr('professional_vehicle_diagnostics'),
          textAlign: TextAlign.center,
          style: AppTextStyles.label.copyWith(
            fontWeight: FontWeight.w400,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  /// Segmented control: a card-colored track with a cyan pill on the
  /// selected tab (dark text on cyan, like the primary button).
  Widget _buildTabBar() {
    return Container(
      // At least 48 px tall on short phones.
      height: (52.h).clamp(48.0, double.infinity),
      padding: EdgeInsets.all(4.r),
      decoration: BoxDecoration(
        color: KitColors.card,
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(color: KitColors.line),
      ),
      child: TabBar(
        controller: _tabController,
        indicatorSize: TabBarIndicatorSize.tab,
        dividerHeight: 0,
        indicator: BoxDecoration(
          color: AppColors.accentCyan,
          borderRadius: BorderRadius.circular(14.r),
        ),
        splashBorderRadius: BorderRadius.circular(14.r),
        labelColor: AppColors.onAccent,
        unselectedLabelColor: AppColors.textSecondary,
        labelStyle: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
        unselectedLabelStyle: AppTextStyles.body.copyWith(
          fontWeight: FontWeight.w500,
        ),
        tabs: [
          Tab(text: context.tr('login_tab')),
          Tab(text: context.tr('signup_tab')),
        ],
      ),
    );
  }

  Widget _buildTabContent() {
    return SizedBox(
      height: 500.h,
      child: TabBarView(
        controller: _tabController,
        children: [_buildLoginForm(), _buildSignupForm()],
      ),
    );
  }

  Widget _buildLoginForm() {
    return Form(
      key: _loginFormKey,
      child: Column(
        children: [
          _buildTextField(
            controller: _loginEmailController,
            label: context.tr('email'),
            icon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
            validator: (value) {
              if (value == null || value.isEmpty) {
                return context.tr('enter_email');
              }
              if (!value.contains('@')) return context.tr('invalid_email');
              return null;
            },
          ),
          SizedBox(height: 14.h),
          _buildTextField(
            controller: _loginPasswordController,
            label: context.tr('password'),
            icon: Icons.lock_outline,
            isPassword: true,
            isPasswordVisible: _isLoginPasswordVisible,
            onTogglePassword: () {
              setState(
                () => _isLoginPasswordVisible = !_isLoginPasswordVisible,
              );
            },
            validator: (value) {
              if (value == null || value.isEmpty) {
                return context.tr('enter_password');
              }
              return null;
            },
          ),
          SizedBox(height: 4.h),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: _showForgotPassword,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accentCyan,
                minimumSize: const Size(44, 44),
              ),
              child: Text(
                context.tr('forgot_password'),
                style: AppTextStyles.label.copyWith(
                  color: AppColors.accentCyan,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          SizedBox(height: 20.h),
          _buildSubmitButton(
            text: context.tr('login_tab'),
            icon: Icons.login_rounded,
            onPressed: _isSubmitting ? null : _handleLogin,
            isLoading: _isSubmitting,
          ),
        ],
      ),
    );
  }

  Widget _buildSignupForm() {
    return Form(
      key: _signupFormKey,
      child: SingleChildScrollView(
        child: Column(
          children: [
            _buildTextField(
              controller: _signupNameController,
              label: context.tr('full_name'),
              icon: Icons.person_outline,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return context.tr('enter_full_name');
                }
                return null;
              },
            ),
            SizedBox(height: 14.h),
            _buildTextField(
              controller: _signupEmailController,
              label: context.tr('email'),
              icon: Icons.email_outlined,
              keyboardType: TextInputType.emailAddress,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return context.tr('enter_email');
                }
                if (!value.contains('@')) return context.tr('invalid_email');
                return null;
              },
            ),
            SizedBox(height: 14.h),
            _buildTextField(
              controller: _signupPhoneController,
              label: context.tr('phone'),
              icon: Icons.phone_outlined,
              keyboardType: TextInputType.phone,
              // Phone numbers read left-to-right, also in Arabic.
              ltrInput: true,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return context.tr('enter_phone');
                }
                return null;
              },
            ),
            SizedBox(height: 14.h),
            _buildTextField(
              controller: _signupPasswordController,
              label: context.tr('password'),
              icon: Icons.lock_outline,
              isPassword: true,
              isPasswordVisible: _isSignupPasswordVisible,
              onTogglePassword: () {
                setState(
                  () => _isSignupPasswordVisible = !_isSignupPasswordVisible,
                );
              },
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return context.tr('enter_password');
                }
                if (value.length < 6) return context.tr('password_too_short');
                return null;
              },
            ),
            SizedBox(height: 14.h),
            _buildTextField(
              controller: _signupConfirmPasswordController,
              label: context.tr('confirm_password'),
              icon: Icons.lock_outline,
              isPassword: true,
              isPasswordVisible: _isSignupConfirmPasswordVisible,
              onTogglePassword: () {
                setState(
                  () => _isSignupConfirmPasswordVisible =
                      !_isSignupConfirmPasswordVisible,
                );
              },
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return context.tr('confirm_your_password');
                }
                if (value != _signupPasswordController.text) {
                  return context.tr('passwords_do_not_match');
                }
                return null;
              },
            ),
            SizedBox(height: 24.h),
            _buildSubmitButton(
              text: context.tr('signup_tab'),
              icon: Icons.person_add_alt_rounded,
              onPressed: _isSubmitting ? null : _handleSignup,
              isLoading: _isSubmitting,
            ),
            SizedBox(height: 8.h),
          ],
        ),
      ),
    );
  }

  /// Card-styled field: #1C1B1F fill, hairline border, cyan when focused,
  /// soft red on error.
  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    bool isPassword = false,
    bool isPasswordVisible = false,
    bool ltrInput = false,
    VoidCallback? onTogglePassword,
    String? Function(String?)? validator,
  }) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(16.r),
          borderSide: BorderSide(color: color, width: width),
        );
    final critText = KitTone.crit.color;
    return TextFormField(
      controller: controller,
      obscureText: isPassword && !isPasswordVisible,
      keyboardType: keyboardType,
      validator: validator,
      textDirection: ltrInput ? TextDirection.ltr : null,
      cursorColor: AppColors.accentCyan,
      style: AppTextStyles.body,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: AppTextStyles.body.copyWith(
          color: AppColors.textSecondary,
        ),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith(
          (states) => AppTextStyles.label.copyWith(
            color: states.contains(WidgetState.error)
                ? critText
                : states.contains(WidgetState.focused)
                ? AppColors.accentCyan
                : AppColors.textSecondary,
          ),
        ),
        errorStyle: AppTextStyles.caption.copyWith(
          fontSize: 12.sp,
          color: critText,
        ),
        prefixIcon: Icon(icon, size: 20.r),
        prefixIconColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? AppColors.accentCyan
              : AppColors.textSecondary,
        ),
        suffixIcon: isPassword
            ? IconButton(
                tooltip: context.tr(
                  isPasswordVisible ? 'hide_password' : 'show_password',
                ),
                icon: Icon(
                  isPasswordVisible ? Icons.visibility : Icons.visibility_off,
                  size: 20.r,
                  color: AppColors.textSecondary,
                ),
                onPressed: onTogglePassword,
              )
            : null,
        filled: true,
        fillColor: KitColors.card,
        contentPadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 16.h),
        border: border(KitColors.line),
        enabledBorder: border(KitColors.line),
        focusedBorder: border(AppColors.accentCyan, 1.5),
        errorBorder: border(AppColors.statusCritical.withValues(alpha: 0.7)),
        focusedErrorBorder: border(AppColors.statusCritical, 1.5),
      ),
    );
  }

  Widget _buildSubmitButton({
    required String text,
    required IconData icon,
    required VoidCallback? onPressed,
    bool isLoading = false,
  }) {
    // KitButton's height scales with the screen (.h); keep a 44 px touch
    // target on short phones.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: KitButton(
        label: text,
        icon: icon,
        onPressed: onPressed,
        isLoading: isLoading,
      ),
    );
  }
}
