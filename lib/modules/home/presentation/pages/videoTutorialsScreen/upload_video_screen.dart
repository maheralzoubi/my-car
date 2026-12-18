import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

/// Screen for uploading a tutorial video with metadata and optional tools list.
///
/// There is no tutorial backend (no upload or catalogue endpoint), so the
/// form validates — including that a video was actually picked — but
/// publishing tells the user it is not available yet instead of faking an
/// upload.
class UploadVideoScreen extends StatefulWidget {
  const UploadVideoScreen({super.key});

  @override
  State<UploadVideoScreen> createState() => _UploadVideoScreenState();
}

class _UploadVideoScreenState extends State<UploadVideoScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();

  String selectedCode = 'P0420';
  String selectedDifficulty = 'Intermediate';
  String selectedCost = 'Low (\$0-\$100)';

  final ImagePicker _picker = ImagePicker();
  XFile? _video;
  XFile? _thumbnail;

  /// Set when publish was attempted without a video, to flag the picker.
  bool _videoMissing = false;

  final List<String> codes = [
    'P0420',
    'P0301',
    'P0171',
    'C1201',
    'U0100',
    'Other',
  ];
  final List<String> difficulties = ['Beginner', 'Intermediate', 'Advanced'];
  final List<String> costRanges = [
    'Free',
    'Low (\$0-\$100)',
    'Medium (\$100-\$500)',
    'High (\$500+)',
  ];

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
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
                  padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 24.h),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildUnavailableNotice(),
                        SizedBox(height: 18.h),
                        _buildVideoUploadSection(),
                        SizedBox(height: 18.h),
                        _buildThumbnailSection(),
                        SizedBox(height: 18.h),
                        _buildTitleField(),
                        SizedBox(height: 18.h),
                        _buildDescriptionField(),
                        SizedBox(height: 18.h),
                        _buildCodeSelector(),
                        SizedBox(height: 18.h),
                        _buildDifficultySelector(),
                        SizedBox(height: 18.h),
                        _buildCostSelector(),
                        SizedBox(height: 10.h),
                        _buildToolsSection(),
                        SizedBox(height: 24.h),
                        _buildUploadButton(),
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
      padding: EdgeInsetsDirectional.fromSTEB(4.w, 8.h, 16.w, 8.h),
      child: Row(
        children: [
          IconButton(
            tooltip: context.tr('cancel'),
            icon: Icon(Icons.close, color: AppColors.accentCyan, size: 24.r),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(child: KitHeader(context.tr('upload_tutorial'))),
        ],
      ),
    );
  }

  Widget _buildUnavailableNotice() {
    return KitCard(
      padding: EdgeInsets.all(12.r),
      child: Row(
        children: [
          KitIconBadge(Icons.info_outline_rounded, tone: KitTone.warn, size: 34),
          SizedBox(width: 12.w),
          Expanded(
            child: Text(
              context.tr('tutorial_upload_unavailable'),
              style: AppTextStyles.label.copyWith(
                fontWeight: FontWeight.w400,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickVideo() async {
    final file = await _pick(
      () => _picker.pickVideo(source: ImageSource.gallery),
    );
    if (file == null || !mounted) return;
    setState(() {
      _video = file;
      _videoMissing = false;
    });
  }

  Future<void> _pickThumbnail() async {
    final file = await _pick(
      () => _picker.pickImage(source: ImageSource.gallery, maxWidth: 1280),
    );
    if (file == null || !mounted) return;
    setState(() => _thumbnail = file);
  }

  /// Runs a picker call; null when cancelled or when the picker failed
  /// (permission denied, plugin unavailable — reported in a snackbar).
  Future<XFile?> _pick(Future<XFile?> Function() pick) async {
    try {
      return await pick();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('media_pick_failed'))),
        );
      }
      return null;
    }
  }

  Widget _buildVideoUploadSection() {
    final picked = _video != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionTitle(context.tr('video_file')),
        KitCard(
          onTap: _pickVideo,
          accent: _videoMissing
              ? KitTone.crit.solid
              : (picked ? KitTone.ok.solid : AppColors.accentCyan),
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 22.h),
          child: Column(
            children: [
              KitIconBadge(
                picked ? Icons.movie_outlined : Icons.cloud_upload_outlined,
                tone: _videoMissing
                    ? KitTone.crit
                    : (picked ? KitTone.ok : KitTone.cyan),
                size: 52,
              ),
              SizedBox(height: 12.h),
              Text(
                _video?.name ?? context.tr('tap_select_video'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body.copyWith(
                  fontWeight: FontWeight.w600,
                  color: picked ? AppColors.textLight : AppColors.accentCyan,
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                _videoMissing
                    ? context.tr('video_required')
                    : context.tr('video_constraints'),
                textAlign: TextAlign.center,
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12.sp,
                  color: _videoMissing
                      ? KitTone.crit.color
                      : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildThumbnailSection() {
    final picked = _thumbnail != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionTitle(context.tr('thumbnail')),
        KitCard(
          onTap: _pickThumbnail,
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
          child: Row(
            children: [
              KitIconBadge(
                picked ? Icons.check_circle_outline_rounded : Icons.image_outlined,
                tone: picked ? KitTone.ok : KitTone.cyan,
                size: 40,
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  _thumbnail?.name ?? context.tr('select_thumbnail'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: picked ? AppColors.textLight : AppColors.accentCyan,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
                size: 22.r,
              ),
            ],
          ),
        ),
      ],
    );
  }

  OutlineInputBorder _border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(16.r),
        borderSide: BorderSide(color: color, width: width),
      );

  InputDecoration _fieldDecoration(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: AppTextStyles.body.copyWith(color: AppColors.textMuted),
    filled: true,
    fillColor: KitColors.card,
    contentPadding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
    border: _border(KitColors.line),
    enabledBorder: _border(KitColors.line),
    focusedBorder: _border(AppColors.accentCyan, 1.5),
    errorBorder: _border(KitTone.crit.solid.withValues(alpha: 0.7)),
    focusedErrorBorder: _border(KitTone.crit.solid, 1.5),
    errorStyle: AppTextStyles.caption.copyWith(
      fontSize: 12.sp,
      color: KitTone.crit.color,
    ),
  );

  Widget _buildTitleField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionTitle(context.tr('tutorial_title_label')),
        TextFormField(
          controller: _titleController,
          style: AppTextStyles.body,
          cursorColor: AppColors.accentCyan,
          textInputAction: TextInputAction.next,
          decoration: _fieldDecoration(context.tr('tutorial_title_hint')),
          validator: (value) {
            if (value == null || value.isEmpty) {
              return context.tr('tutorial_title_required');
            }
            return null;
          },
        ),
      ],
    );
  }

  Widget _buildDescriptionField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionTitle(context.tr('description_label')),
        TextFormField(
          controller: _descriptionController,
          style: AppTextStyles.body,
          cursorColor: AppColors.accentCyan,
          maxLines: 5,
          minLines: 4,
          decoration: _fieldDecoration(context.tr('tutorial_desc_hint')),
          validator: (value) {
            if (value == null || value.isEmpty) {
              return context.tr('tutorial_desc_required');
            }
            return null;
          },
        ),
      ],
    );
  }

  /// Selectable pill: soft cyan with a cyan outline when selected, neutral
  /// grey otherwise (the presentation's filter chips).
  Widget _choice({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool expand = false,
    TextDirection? textDirection,
  }) {
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textDirection: textDirection,
      style: AppTextStyles.label.copyWith(
        fontWeight: FontWeight.w600,
        color: selected ? AppColors.accentCyan : AppColors.textLight,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? KitTone.cyan.soft : KitTone.neutral.soft,
        shape: StadiumBorder(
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
            constraints: BoxConstraints(minHeight: 40.r),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 14.w),
              child: expand
                  ? Center(child: text)
                  : Center(widthFactor: 1, child: text),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCodeSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(context.tr('related_code')),
        Wrap(
          spacing: 8.w,
          runSpacing: 8.h,
          children: codes.map((code) {
            final other = code == 'Other';
            return _choice(
              label: other ? context.tr('code_other') : code,
              textDirection: other ? null : TextDirection.ltr,
              selected: selectedCode == code,
              onTap: () => setState(() => selectedCode = code),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildDifficultySelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionTitle(context.tr('difficulty_level')),
        Row(
          children: [
            for (final (i, difficulty) in difficulties.indexed) ...[
              if (i > 0) SizedBox(width: 8.w),
              Expanded(
                child: _choice(
                  label: context.tr('difficulty_${difficulty.toLowerCase()}'),
                  selected: selectedDifficulty == difficulty,
                  expand: true,
                  onTap: () => setState(() => selectedDifficulty = difficulty),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildCostSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionTitle(context.tr('estimated_cost')),
        ...costRanges.map((cost) {
          final isSelected = selectedCost == cost;
          return Padding(
            padding: EdgeInsets.only(bottom: 8.h),
            child: Semantics(
              selected: isSelected,
              inMutuallyExclusiveGroup: true,
              child: KitCard(
                onTap: () => setState(() => selectedCost = cost),
                accent: isSelected ? AppColors.accentCyan : null,
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 13.h),
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 22.r,
                      color: isSelected
                          ? AppColors.accentCyan
                          : AppColors.textMuted,
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Text(
                        _costLabel(cost),
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w600,
                          color: isSelected
                              ? AppColors.accentCyan
                              : AppColors.textLight,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildToolsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSectionTitle(context.tr('tools_parts_optional')),
        KitCard(
          // No tools editor yet: say so instead of a dead row.
          onTap: () => ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(context.tr('tools_list_unavailable'))),
            ),
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
          child: Row(
            children: [
              const KitIconBadge(Icons.add_rounded, size: 36),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  context.tr('add_tools_list'),
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.accentCyan,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUploadButton() {
    return KitButton(
      label: context.tr('publish_tutorial'),
      icon: Icons.file_upload_outlined,
      onPressed: _handleUpload,
    );
  }

  String _costLabel(String cost) {
    switch (costRanges.indexOf(cost)) {
      case 0:
        return context.tr('cost_free');
      case 1:
        return context.tr('cost_low');
      case 2:
        return context.tr('cost_medium');
      case 3:
        return context.tr('cost_high');
      default:
        return cost;
    }
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  void _handleUpload() {
    final formValid = _formKey.currentState!.validate();
    setState(() => _videoMissing = _video == null);
    if (!formValid || _video == null) return;

    // Nothing to upload to: say so instead of simulating a publish.
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: KitColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: const BorderSide(color: KitColors.line),
        ),
        icon: const KitIconBadge(Icons.schedule_rounded, tone: KitTone.warn),
        title: Text(
          context.tr('tutorial_upload_unavailable_title'),
          style: AppTextStyles.title,
        ),
        content: Text(
          context.tr('tutorial_upload_unavailable'),
          textAlign: TextAlign.center,
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
        actions: [
          KitButton(
            label: context.tr('ok'),
            compact: true,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}
