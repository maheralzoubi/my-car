import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../../core/app_services.dart';
import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import '../settingsScreen/settings_screen.dart'
    show SettingsChevron, SettingsSection, SettingsTile;
import 'profile_avatar.dart';

/// Screen for editing user profile: name, email, phone, location, avatar, password.
///
/// The backend only has /auth/login and /auth/register — no profile update,
/// password change or avatar upload — so edits and the photo are stored on
/// this device ([Session.updateProfile], [ProfilePhotoStore]) and the UI
/// says so; changing the password is not possible yet.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  /// Minimum time the save spinner shows, so the press registers visibly
  /// even though the local write is near-instant.
  static const Duration _minSaveFeedback = Duration(milliseconds: 600);

  final _formKey = GlobalKey<FormState>();
  final _session = AppServices.instance.session;
  late final TextEditingController _nameController =
      TextEditingController(text: _session.name ?? '');
  late final TextEditingController _emailController =
      TextEditingController(text: _session.email ?? '');
  late final TextEditingController _phoneController =
      TextEditingController(text: _session.phone ?? '');
  late final TextEditingController _locationController =
      TextEditingController(text: _session.location ?? '');
  final ImagePicker _picker = ImagePicker();

  bool isSaving = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 28.h),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildAvatarSection(),
                        SizedBox(height: 24.h),
                        KitCard(
                          padding: EdgeInsets.fromLTRB(14.w, 16.h, 14.w, 18.h),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildNameField(),
                              SizedBox(height: 16.h),
                              _buildEmailField(),
                              SizedBox(height: 16.h),
                              _buildPhoneField(),
                              SizedBox(height: 16.h),
                              _buildLocationField(),
                            ],
                          ),
                        ),
                        SizedBox(height: 24.h),
                        _buildPasswordSection(),
                        SizedBox(height: 28.h),
                        _buildSaveButton(),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(6.w, 8.h, 16.w, 10.h),
      child: Row(
        children: [
          IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            icon: Icon(Icons.close, color: AppColors.accentCyan, size: 24.r),
            onPressed: () => Navigator.pop(context),
          ),
          SizedBox(width: 2.w),
          Expanded(child: KitHeader(context.tr('edit_profile'))),
        ],
      ),
    );
  }

  Widget _buildAvatarSection() {
    final badge = 40.r;
    return Center(
      child: Stack(
        children: [
          Padding(
            // Room for the camera button to sit on the ring.
            padding: EdgeInsets.all(4.r),
            child: ProfileAvatar(size: 108.r, fontSize: 38.sp),
          ),
          PositionedDirectional(
            bottom: 0,
            end: 0,
            child: Tooltip(
              message: context.tr('change_profile_picture'),
              child: Semantics(
                button: true,
                label: context.tr('change_profile_picture'),
                excludeSemantics: true,
                child: Material(
                  color: AppColors.accentCyan,
                  shape: const CircleBorder(
                    side: BorderSide(color: KitColors.screen, width: 3),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _showAvatarOptions,
                    child: SizedBox(
                      width: badge,
                      height: badge,
                      child: Icon(
                        Icons.camera_alt,
                        color: AppColors.onAccent,
                        size: 19.r,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNameField() {
    return _LabeledField(
      label: context.tr('full_name'),
      child: TextFormField(
        controller: _nameController,
        style: _fieldStyle,
        textInputAction: TextInputAction.next,
        decoration: _buildInputDecoration(
          hintText: context.tr('enter_full_name'),
          prefixIcon: Icons.person_outline_rounded,
        ),
        validator: (value) {
          if (value == null || value.isEmpty) {
            return context.tr('please_enter_name');
          }
          return null;
        },
      ),
    );
  }

  /// Emails and phone numbers are typed left-to-right also in Arabic (a
  /// leading "+" stays in front), kept on the locale's side of the field.
  TextAlign get _ltrAlign => Directionality.of(context) == TextDirection.rtl
      ? TextAlign.right
      : TextAlign.left;

  Widget _buildEmailField() {
    return _LabeledField(
      label: context.tr('email_address'),
      child: TextFormField(
        controller: _emailController,
        style: _fieldStyle,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.next,
        textDirection: TextDirection.ltr,
        textAlign: _ltrAlign,
        decoration: _buildInputDecoration(
          hintText: context.tr('enter_email'),
          prefixIcon: Icons.mail_outline_rounded,
        ),
        validator: (value) {
          if (value == null || value.isEmpty) {
            return context.tr('please_enter_email');
          }
          if (!value.contains('@')) {
            return context.tr('invalid_email');
          }
          return null;
        },
      ),
    );
  }

  Widget _buildPhoneField() {
    return _LabeledField(
      label: context.tr('phone'),
      child: TextFormField(
        controller: _phoneController,
        style: _fieldStyle,
        keyboardType: TextInputType.phone,
        textInputAction: TextInputAction.next,
        textDirection: TextDirection.ltr,
        textAlign: _ltrAlign,
        decoration: _buildInputDecoration(
          hintText: context.tr('enter_phone'),
          prefixIcon: Icons.phone_iphone_rounded,
        ),
        validator: (value) {
          if (value == null || value.isEmpty) {
            return context.tr('please_enter_phone');
          }
          return null;
        },
      ),
    );
  }

  Widget _buildLocationField() {
    return _LabeledField(
      label: context.tr('location_label'),
      child: TextFormField(
        controller: _locationController,
        style: _fieldStyle,
        textInputAction: TextInputAction.done,
        decoration: _buildInputDecoration(
          hintText: context.tr('enter_location'),
          prefixIcon: Icons.location_on_outlined,
        ),
      ),
    );
  }

  Widget _buildPasswordSection() {
    return SettingsSection(
      title: context.tr('security'),
      children: [
        SettingsTile(
          icon: Icons.lock_outline_rounded,
          tone: KitTone.orange,
          title: context.tr('change_password'),
          subtitle: context.tr('update_your_password'),
          trailing: const SettingsChevron(),
          onTap: _showChangePasswordDialog,
        ),
      ],
    );
  }

  Widget _buildSaveButton() {
    return KitButton(
      label: context.tr('save_changes'),
      icon: Icons.check_rounded,
      isLoading: isSaving,
      onPressed: isSaving ? null : _handleSave,
    );
  }

  TextStyle get _fieldStyle => AppTextStyles.body.copyWith(height: 1.3);

  InputDecoration _buildInputDecoration({
    required String hintText,
    required IconData prefixIcon,
  }) => _kitInputDecoration(hintText: hintText, prefixIcon: prefixIcon);

  void _showAvatarOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: KitColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        side: const BorderSide(color: KitColors.line),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(12.w, 12.h, 12.w, 12.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40.w,
                height: 4.h,
                decoration: BoxDecoration(
                  color: KitColors.raised,
                  borderRadius: BorderRadius.circular(10.r),
                ),
              ),
              SizedBox(height: 16.h),
              Text(
                context.tr('change_profile_picture'),
                style: AppTextStyles.title,
              ),
              SizedBox(height: 12.h),
              _sheetOption(
                Icons.photo_camera_outlined,
                context.tr('take_photo'),
                KitTone.cyan,
                () {
                  Navigator.pop(context);
                  _pickAvatar(ImageSource.camera);
                },
              ),
              _sheetOption(
                Icons.photo_library_outlined,
                context.tr('choose_from_gallery'),
                KitTone.cyan,
                () {
                  Navigator.pop(context);
                  _pickAvatar(ImageSource.gallery);
                },
              ),
              _sheetOption(
                Icons.delete_outline_rounded,
                context.tr('remove_photo'),
                KitTone.crit,
                () {
                  Navigator.pop(context);
                  AppServices.instance.profilePhoto.clear();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetOption(
    IconData icon,
    String label,
    KitTone tone,
    VoidCallback onTap,
  ) {
    return ListTile(
      minTileHeight: 56,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14.r)),
      leading: KitIconBadge(icon, tone: tone, size: 38),
      title: Text(
        label,
        style: AppTextStyles.body.copyWith(
          fontWeight: FontWeight.w600,
          color: tone == KitTone.crit ? tone.color : AppColors.textLight,
        ),
      ),
      onTap: onTap,
    );
  }

  Future<void> _pickAvatar(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );
      if (file == null) return; // cancelled
      final bytes = await file.readAsBytes();
      await AppServices.instance.profilePhoto.save(bytes);
    } catch (_) {
      // Permission denied, no camera, plugin unavailable…
      if (!mounted) return;
      _showSnack(context.tr('photo_pick_failed'));
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  /// The backend has no password-change endpoint, so a valid entry is not
  /// sent anywhere — the user is told it is not available yet instead of
  /// being shown a fake success.
  Future<void> _showChangePasswordDialog() async {
    final valid = await showDialog<bool>(
      context: context,
      builder: (_) => const _ChangePasswordDialog(),
    );
    if (valid == true && mounted) {
      _showSnack(context.tr('password_change_unavailable'));
    }
  }

  Future<void> _handleSave() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => isSaving = true);

    final results = await Future.wait<Object?>([
      _session.updateProfile(
        name: _nameController.text.trim(),
        email: _emailController.text.trim(),
        phone: _phoneController.text.trim(),
        location: _locationController.text.trim(),
      ),
      Future<void>.delayed(_minSaveFeedback),
    ]);
    final persisted = results.first == true;

    if (!mounted) return;
    setState(() => isSaving = false);

    // Secure storage could not be written: the edit would be lost on the
    // next restart, so it is not reported as saved.
    if (!persisted) {
      _showSnack(context.tr('profile_save_failed'));
      return;
    }

    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: KitColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: const BorderSide(color: KitColors.line),
        ),
        icon: const KitIconBadge(
          Icons.check_circle_outline_rounded,
          tone: KitTone.ok,
          size: 48,
        ),
        title: Text(context.tr('success'), style: AppTextStyles.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.tr('profile_updated'), style: AppTextStyles.body),
            SizedBox(height: 10.h),
            // Honest about where the edit went: this device only.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: 1.h),
                  child: Icon(
                    Icons.phone_android_rounded,
                    size: 16.r,
                    color: AppColors.textSecondary,
                  ),
                ),
                SizedBox(width: 6.w),
                Expanded(
                  child: Text(
                    context.tr('profile_saved_on_device'),
                    style: AppTextStyles.label.copyWith(
                      fontWeight: FontWeight.w400,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actionsPadding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
        actions: [
          KitButton(
            label: context.tr('done'),
            compact: true,
            expand: false,
            onPressed: () {
              Navigator.pop(context);
              Navigator.pop(this.context);
            },
          ),
        ],
      ),
    );
  }
}

/// Bold caption above a form field.
class _LabeledField extends StatelessWidget {
  const _LabeledField({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(start: 4.w, bottom: 8.h),
          child: Text(
            label,
            style: AppTextStyles.label.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        child,
      ],
    );
  }
}

/// The design's input: raised fill, hairline border, cyan focus ring, red
/// error ring, 16px corners. [hintText] or [labelText].
InputDecoration _kitInputDecoration({
  String? hintText,
  String? labelText,
  IconData? prefixIcon,
}) {
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(16.r),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    hintText: hintText,
    hintStyle: AppTextStyles.body.copyWith(color: AppColors.textMuted),
    labelText: labelText,
    labelStyle: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
    floatingLabelStyle: AppTextStyles.label.copyWith(
      color: AppColors.accentCyan,
    ),
    prefixIcon: prefixIcon == null
        ? null
        : Icon(prefixIcon, color: AppColors.accentCyan, size: 20.r),
    filled: true,
    fillColor: const Color(0x0AFFFFFF), // white 4%, as the design's tiles
    contentPadding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
    errorStyle: AppTextStyles.caption.copyWith(color: KitTone.crit.color),
    errorMaxLines: 2,
    border: border(KitColors.line),
    enabledBorder: border(KitColors.line),
    focusedBorder: border(AppColors.accentCyan, 1.5),
    errorBorder: border(AppColors.statusCritical),
    focusedErrorBorder: border(AppColors.statusCritical, 1.5),
  );
}

/// Change-password form. Pops `true` once the three fields are valid (the
/// caller then explains that the change can't be applied yet).
class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    final String? problem;
    if (_current.text.isEmpty || _next.text.isEmpty || _confirm.text.isEmpty) {
      problem = context.tr('fill_all_password_fields');
    } else if (_next.text.length < 6) {
      problem = context.tr('password_too_short');
    } else if (_next.text != _confirm.text) {
      problem = context.tr('passwords_do_not_match');
    } else {
      problem = null;
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.pop(context, true);
  }

  Widget _field(TextEditingController controller, String label) {
    return TextField(
      controller: controller,
      obscureText: true,
      style: AppTextStyles.body.copyWith(height: 1.3),
      decoration: _kitInputDecoration(labelText: label),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: KitColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20.r),
        side: const BorderSide(color: KitColors.line),
      ),
      title: Text(context.tr('change_password'), style: AppTextStyles.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Up-front notice: the change can't be applied yet.
            Container(
              padding: EdgeInsets.all(10.r),
              decoration: BoxDecoration(
                color: KitTone.orange.soft,
                borderRadius: BorderRadius.circular(12.r),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18.r,
                    color: AppColors.accentOrange,
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: Text(
                      context.tr('password_change_unavailable'),
                      style: AppTextStyles.label.copyWith(
                        color: AppColors.accentOrange,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 16.h),
            _field(_current, context.tr('current_password')),
            SizedBox(height: 12.h),
            _field(_next, context.tr('new_password')),
            SizedBox(height: 12.h),
            _field(_confirm, context.tr('confirm_new_password')),
            if (_error != null) ...[
              SizedBox(height: 12.h),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: AppTextStyles.label.copyWith(
                    color: KitTone.crit.color,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actionsPadding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
      actions: [
        KitButton(
          label: context.tr('cancel'),
          variant: KitButtonVariant.raised,
          compact: true,
          expand: false,
          onPressed: () => Navigator.pop(context),
        ),
        KitButton(
          label: context.tr('update'),
          compact: true,
          expand: false,
          onPressed: _submit,
        ),
      ],
    );
  }
}
