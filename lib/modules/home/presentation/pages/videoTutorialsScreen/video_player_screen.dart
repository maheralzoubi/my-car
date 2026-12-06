import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import 'video_tutorials_screen.dart' show TutorialThumb;

/// Screen for playing a tutorial video. Receives [tutorial] from route arguments.
class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({super.key, required this.tutorial});

  final Map<String, dynamic> tutorial;

  /// Builds [VideoPlayerScreen] from [ModalRoute.of(context)?.settings.arguments].
  static Widget fromContext(BuildContext context) {
    final args = ModalRoute.of(context)?.settings.arguments;
    final tutorial = args is Map<String, dynamic> ? args : <String, dynamic>{};
    return VideoPlayerScreen(tutorial: tutorial);
  }

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  // Video surface: black with white overlay controls, as on any player.
  static const Color _videoBackground = Colors.black;
  static const Color _overlayText = AppColors.white;
  static const Color _overlayScrim = Color(0xB3000000); // black 70%

  bool isPlaying = false;
  bool isFullscreen = false;
  double currentPosition = 0.0;

  /// Length in seconds, from the tutorial's duration ("15 min", the
  /// localized "15 دقيقة" or "12:30"); 100 s when it cannot be read.
  late final double totalDuration = (_durationSeconds ?? 100).toDouble();

  int? get _durationSeconds {
    final raw = widget.tutorial['duration'] as String?;
    if (raw == null) return null;
    final clock = RegExp(r'^\s*(\d+):(\d{2})\s*$').firstMatch(raw);
    final minutes = RegExp(r'\d+').firstMatch(raw);
    final seconds = clock != null
        ? int.parse(clock.group(1)!) * 60 + int.parse(clock.group(2)!)
        : minutes == null
        ? null
        : int.parse(minutes.group(0)!) * 60;
    return seconds == null || seconds <= 0 ? null : seconds;
  }

  /// Player clock: m:ss, in Western digits, in every language.
  static String _clock(double seconds) {
    final s = seconds.floor();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  String get _instructor => widget.tutorial['instructor'] as String? ?? '—';
  String get _instructorLetter {
    final s = _instructor;
    return s.isNotEmpty ? s.substring(0, 1).toUpperCase() : '?';
  }

  KitTone get _tone => widget.tutorial['tone'] as KitTone? ?? KitTone.cyan;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              _buildVideoPlayer(),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 24.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildVideoInfo(),
                      SizedBox(height: 16.h),
                      _buildInstructorInfo(),
                      SizedBox(height: 20.h),
                      _buildDescription(),
                      SizedBox(height: 20.h),
                      _buildToolsAndParts(),
                      SizedBox(height: 20.h),
                      _buildRelatedVideos(),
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

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(4.w, 4.h, 8.w, 4.h),
      child: Row(
        children: [
          IconButton(
            tooltip: context.tr('back'),
            icon: Icon(
              Icons.arrow_back,
              color: AppColors.accentCyan,
              size: 24.r,
            ),
            onPressed: () => Navigator.pop(context),
          ),
          const Spacer(),
          IconButton(
            tooltip: context.tr('pip_mode'),
            icon: Icon(
              Icons.picture_in_picture_alt,
              color: AppColors.textLight,
              size: 22.r,
            ),
            onPressed: _showPIPDialog,
          ),
          IconButton(
            tooltip: context.tr('video_share'),
            icon: Icon(Icons.share, color: AppColors.textLight, size: 22.r),
            onPressed: () => _showSnack('tutorial_action_unavailable'),
          ),
        ],
      ),
    );
  }

  Widget _buildVideoPlayer() {
    // Elapsed and total use the same m:ss clock (not "0:00 … 15 min").
    final duration = _durationSeconds == null ? '--:--' : _clock(totalDuration);
    final radius = BorderRadius.circular(20.r);

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ClipRRect(
          borderRadius: radius,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _videoBackground,
              border: Border.all(color: KitColors.line),
              borderRadius: radius,
            ),
            child: Stack(
              children: [
                // Poster: the tutorial's tone, faded into the black surface.
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.55,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: TutorialThumb.gradientFor(_tone),
                      ),
                    ),
                  ),
                ),
                // Honest label: there is no real video behind the samples.
                PositionedDirectional(
                  top: 10.r,
                  start: 10.r,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: _overlayScrim,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: KitChip(
                      context.tr('tutorial_sample_badge'),
                      tone: KitTone.warn,
                    ),
                  ),
                ),
                Center(
                  child: Semantics(
                    button: true,
                    label: context.tr(isPlaying ? 'video_pause' : 'video_play'),
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          isPlaying = !isPlaying;
                        });
                        // There is no video source behind the sample catalogue.
                        if (isPlaying) _showSnack('video_playback_unavailable');
                      },
                      child: Container(
                        width: 60.r,
                        height: 60.r,
                        decoration: BoxDecoration(
                          color: AppColors.accentCyan,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.accentCyan.withValues(
                                alpha: 0.4,
                              ),
                              blurRadius: 18,
                            ),
                          ],
                        ),
                        child: Icon(
                          isPlaying ? Icons.pause : Icons.play_arrow,
                          color: AppColors.onAccent,
                          size: 34.r,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [AppColors.transparent, _overlayScrim],
                      ),
                    ),
                    // A timeline runs left to right in every language.
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(4.w, 12.h, 4.w, 6.h),
                        child: Row(
                          children: [
                            _timeLabel(_clock(currentPosition)),
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3,
                                  activeTrackColor: AppColors.accentCyan,
                                  inactiveTrackColor: _overlayText.withValues(
                                    alpha: 0.3,
                                  ),
                                  thumbColor: AppColors.accentCyan,
                                  overlayColor: AppColors.accentCyan.withValues(
                                    alpha: 0.2,
                                  ),
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6,
                                  ),
                                ),
                                child: Slider(
                                  value: currentPosition,
                                  max: totalDuration,
                                  onChanged: (value) {
                                    setState(() {
                                      currentPosition = value;
                                    });
                                  },
                                ),
                              ),
                            ),
                            _timeLabel(duration),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _timeLabel(String text) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 8.w),
    child: Text(
      text,
      textDirection: TextDirection.ltr,
      style: AppTextStyles.caption.copyWith(
        fontSize: 11.sp,
        color: _overlayText,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );

  Widget _buildVideoInfo() {
    final code = widget.tutorial['code'] as String? ?? '—';
    final title = widget.tutorial['title'] as String? ?? '—';
    final views = widget.tutorial['views'] as String? ?? '—';
    final rating = widget.tutorial['rating']?.toString() ?? '—';
    final difficulty = widget.tutorial['difficulty'] as String?;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6.w,
          runSpacing: 4.h,
          children: [
            KitChip(code, tone: KitTone.cyan),
            if (_difficultyKey(difficulty) case final key?)
              KitChip(context.tr(key), tone: _difficultyTone(difficulty)),
          ],
        ),
        SizedBox(height: 10.h),
        Text(
          title,
          style: AppTextStyles.headline.copyWith(fontSize: 20.sp, height: 1.35),
        ),
        SizedBox(height: 8.h),
        Wrap(
          spacing: 16.w,
          runSpacing: 4.h,
          children: [
            _meta(
              Icons.visibility_outlined,
              AppColors.textSecondary,
              context.tr('views_count').replaceAll('{n}', views),
            ),
            _meta(
              Icons.star_rounded,
              KitTone.warn.color,
              context.tr('rating_value').replaceAll('{n}', rating),
            ),
          ],
        ),
        SizedBox(height: 14.h),
        Row(
          children: [
            Expanded(
              child: KitButton(
                label: context.tr('like'),
                icon: Icons.thumb_up_outlined,
                variant: KitButtonVariant.raised,
                compact: true,
                onPressed: () => _showSnack('tutorial_action_unavailable'),
              ),
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: KitButton(
                label: context.tr('save'),
                icon: Icons.bookmark_border,
                variant: KitButtonVariant.raised,
                compact: true,
                onPressed: () => _showSnack('tutorial_action_unavailable'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _meta(IconData icon, Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16.r, color: color),
        SizedBox(width: 5.w),
        Text(
          text,
          style: AppTextStyles.label.copyWith(
            fontWeight: FontWeight.w400,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildInstructorInfo() {
    final uploadedBy = widget.tutorial['uploadedBy'] as String? ?? '—';

    return KitCard(
      padding: EdgeInsets.all(14.r),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 44.r,
              height: 44.r,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: KitTone.cyan.soft,
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.accentCyan.withValues(alpha: 0.3),
                ),
              ),
              child: Text(
                _instructorLetter,
                style: AppTextStyles.title.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.accentCyan,
                ),
              ),
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _instructor,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  uploadedBy,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                ),
              ],
            ),
          ),
          SizedBox(width: 8.w),
          Flexible(
            child: KitButton(
              label: context.tr('subscribe'),
              compact: true,
              expand: false,
              onPressed: () => _showSnack('tutorial_action_unavailable'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
    padding: EdgeInsets.only(bottom: 10.h),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: AppTextStyles.title.copyWith(fontWeight: FontWeight.w700),
      ),
    ),
  );

  Widget _buildDescription() {
    final code = widget.tutorial['code'] as String? ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context.tr('description_label')),
        KitCard(
          child: Text(
            context.tr('tutorial_description_body').replaceAll('{code}', code),
            style: AppTextStyles.body.copyWith(
              color: AppColors.textSecondary,
              height: 1.6,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildToolsAndParts() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context.tr('tools_parts_needed')),
        Wrap(
          spacing: 8.w,
          runSpacing: 8.h,
          children: [
            for (final key in const [
              'tool_socket_set',
              'tool_o2_sensor',
              'tool_anti_seize',
              'tool_safety_gloves',
            ])
              KitChip(
                context.tr(key),
                tone: KitTone.cyan,
                icon: Icons.build_outlined,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildRelatedVideos() {
    const tones = [KitTone.orange, KitTone.ok, KitTone.warn];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context.tr('related_videos')),
        SizedBox(
          height: 168.r,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: tones.length,
            separatorBuilder: (_, _) => SizedBox(width: 10.w),
            itemBuilder: (context, index) {
              final title = context
                  .tr('related_tutorial_n')
                  .replaceAll('{n}', '${index + 1}');
              return SizedBox(
                width: 168.r,
                child: KitCard(
                  padding: EdgeInsets.all(8.r),
                  // Sample entries: nothing to open yet.
                  onTap: () => _showSnack('tutorial_action_unavailable'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TutorialThumb(
                        tone: tones[index],
                        width: 150,
                        iconSize: 28,
                        duration: context
                            .tr('minutes_n')
                            .replaceAll('{n}', '12'),
                      ),
                      SizedBox(height: 8.h),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.label.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  String? _difficultyKey(String? difficulty) => switch (difficulty) {
    'Beginner' => 'difficulty_beginner',
    'Intermediate' => 'difficulty_intermediate',
    'Advanced' => 'difficulty_advanced',
    _ => null,
  };

  KitTone _difficultyTone(String? difficulty) => switch (difficulty) {
    'Beginner' => KitTone.ok,
    'Intermediate' => KitTone.warn,
    'Advanced' => KitTone.orange,
    _ => KitTone.cyan,
  };

  /// Honest feedback for controls with nothing behind them yet (sample
  /// catalogue, no video plugin or tutorial backend).
  void _showSnack(String key) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.tr(key))));
  }

  void _showPIPDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: KitColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: const BorderSide(color: KitColors.line),
        ),
        title: Text(context.tr('pip_mode'), style: AppTextStyles.title),
        content: Text(
          context.tr('pip_prompt'),
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
        actions: [
          KitButton(
            label: context.tr('cancel'),
            variant: KitButtonVariant.raised,
            compact: true,
            expand: false,
            onPressed: () => Navigator.pop(context),
          ),
          KitButton(
            label: context.tr('enable_pip'),
            compact: true,
            expand: false,
            onPressed: () {
              Navigator.pop(context);
              _showSnack('pip_unavailable');
            },
          ),
        ],
      ),
    );
  }
}
