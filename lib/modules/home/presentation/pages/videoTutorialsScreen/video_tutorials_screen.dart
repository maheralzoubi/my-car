import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

/// Thumbnail of a sample tutorial: a gradient in the tutorial's tone with a
/// play mark (the presentation's video list). Shared with the player.
class TutorialThumb extends StatelessWidget {
  const TutorialThumb({
    super.key,
    required this.tone,
    this.duration,
    this.width = 104,
    this.iconSize = 24,
  });

  final KitTone tone;
  final String? duration;
  final double width;
  final double iconSize;

  /// Duration badge over the picture (video overlay convention).
  static const Color scrim = Color(0x99000000); // black 60%

  static LinearGradient gradientFor(KitTone tone) => LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [
      Color.lerp(tone.solid, Colors.black, 0.68)!,
      Color.lerp(tone.solid, Colors.black, 0.18)!,
    ],
  );

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: width.r,
        height: width.r * 0.64,
        decoration: BoxDecoration(
          gradient: gradientFor(tone),
          borderRadius: BorderRadius.circular(12.r),
        ),
        child: Stack(
          children: [
            Center(
              child: Icon(
                Icons.play_circle_outline_rounded,
                color: AppColors.white,
                size: iconSize.r,
              ),
            ),
            if (duration != null)
              PositionedDirectional(
                bottom: 4.r,
                end: 4.r,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: scrim,
                    borderRadius: BorderRadius.circular(5.r),
                  ),
                  child: Text(
                    duration!,
                    maxLines: 1,
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 10.sp,
                      color: AppColors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class VideoTutorialsScreen extends StatefulWidget {
  const VideoTutorialsScreen({super.key});

  @override
  State<VideoTutorialsScreen> createState() => _VideoTutorialsScreenState();
}

class _VideoTutorialsScreenState extends State<VideoTutorialsScreen> {
  String selectedFilter = 'All';
  String selectedDifficulty = 'All';
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  /// Header bookmark toggle: only saved tutorials.
  bool _savedOnly = false;

  /// Built-in SAMPLE catalogue: there is no tutorial backend (no endpoint
  /// lists or serves videos), so these entries are placeholders and the
  /// screen labels them as such. Titles/costs are localization keys; the
  /// view/rating figures are illustrative only. `tone` colors the thumbnail.
  late List<Map<String, dynamic>> _tutorials;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _tutorials = [
      {
        'id': '1',
        'titleKey': 'tut_title_o2_sensor',
        'code': 'P0420',
        'duration': '15 min',
        'difficulty': 'Intermediate',
        'views': '125K',
        'rating': 4.8,
        'tone': KitTone.cyan,
        'costKey': 'cost_low',
        'bookmarked': false,
      },
      {
        'id': '2',
        'titleKey': 'tut_title_misfire',
        'code': 'P0301',
        'duration': '22 min',
        'difficulty': 'Advanced',
        'views': '89K',
        'rating': 4.9,
        'tone': KitTone.orange,
        'costKey': 'cost_medium',
        'bookmarked': true,
      },
      {
        'id': '3',
        'titleKey': 'tut_title_check_engine',
        'code': 'General',
        'duration': '8 min',
        'difficulty': 'Beginner',
        'views': '250K',
        'rating': 4.7,
        'tone': KitTone.warn,
        'costKey': 'cost_free',
        'bookmarked': false,
      },
      {
        'id': '4',
        'titleKey': 'tut_title_abs',
        'code': 'C1201',
        'duration': '18 min',
        'difficulty': 'Intermediate',
        'views': '67K',
        'rating': 4.6,
        'tone': KitTone.crit,
        'costKey': 'cost_medium',
        'bookmarked': false,
      },
      {
        'id': '5',
        'titleKey': 'tut_title_maf',
        'code': 'P0100',
        'duration': '10 min',
        'difficulty': 'Beginner',
        'views': '180K',
        'rating': 4.9,
        'tone': KitTone.ok,
        'costKey': 'cost_low',
        'bookmarked': true,
      },
    ];
  }

  String _title(Map<String, dynamic> t) => context.tr(t['titleKey'] as String);

  List<Map<String, dynamic>> get filteredTutorials {
    final query = _query.trim().toLowerCase();
    return _tutorials.where((tutorial) {
      final matchesFilter =
          selectedFilter == 'All' ||
          tutorial['code'].toString().contains(selectedFilter);
      final matchesDifficulty =
          selectedDifficulty == 'All' ||
          tutorial['difficulty'] == selectedDifficulty;
      final matchesQuery =
          query.isEmpty ||
          _title(tutorial).toLowerCase().contains(query) ||
          tutorial['code'].toString().toLowerCase().contains(query);
      final matchesSaved =
          !_savedOnly || (tutorial['bookmarked'] as bool? ?? false);
      return matchesFilter && matchesDifficulty && matchesQuery && matchesSaved;
    }).toList();
  }

  /// Route arguments for the player: the entry with its display strings
  /// resolved for the current locale.
  Map<String, dynamic> _playerArgs(Map<String, dynamic> t) => {
    ...t,
    'title': _title(t),
    if (t['code'] == 'General') 'code': context.tr('tutorial_filter_general'),
    'instructor': context.tr('tutorial_sample_author'),
    'uploadedBy': context.tr('tutorial_sample_badge'),
    'cost': context.tr(t['costKey'] as String),
    'duration': _durationLabel(t['duration'] as String?),
  };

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
              _buildSearchBar(),
              _buildFilterChips(),
              _buildSampleNotice(),
              Expanded(child: _buildTutorialsList()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(4.w, 8.h, 12.w, 4.h),
      child: Row(
        children: [
          IconButton(
            tooltip: context.tr('back'),
            icon: Icon(Icons.arrow_back, color: AppColors.accentCyan, size: 24.r),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(child: KitHeader(context.tr('video_tutorials'))),
          IconButton(
            tooltip: context.tr(
              _savedOnly ? 'tutorial_show_all' : 'tutorial_saved_only',
            ),
            isSelected: _savedOnly,
            onPressed: () => setState(() => _savedOnly = !_savedOnly),
            icon: Icon(
              _savedOnly ? Icons.bookmarks : Icons.bookmarks_outlined,
              color: _savedOnly ? AppColors.accentCyan : AppColors.textSecondary,
              size: 22.r,
            ),
          ),
          _buildUploadChip(),
        ],
      ),
    );
  }

  /// The presentation's "رفع" chip, with a 44 px touch target.
  Widget _buildUploadChip() {
    return Semantics(
      button: true,
      label: context.tr('upload_tutorial'),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => Navigator.pushNamed(context, AppRoutes.uploadVideo),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            child: KitChip(
              context.tr('upload'),
              tone: KitTone.cyan,
              icon: Icons.file_upload_outlined,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 6.h),
      child: TextField(
        controller: _searchController,
        onChanged: (v) => setState(() => _query = v),
        style: AppTextStyles.body,
        cursorColor: AppColors.accentCyan,
        decoration: InputDecoration(
          hintText: context.tr('search_tutorials'),
          hintStyle: AppTextStyles.body.copyWith(color: AppColors.textMuted),
          prefixIcon: Icon(
            Icons.search_rounded,
            color: AppColors.textSecondary,
            size: 20.r,
          ),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: context.tr('cancel'),
                  icon: Icon(
                    Icons.close_rounded,
                    color: AppColors.textSecondary,
                    size: 18.r,
                  ),
                  onPressed: () => setState(() {
                    _searchController.clear();
                    _query = '';
                  }),
                ),
          filled: true,
          fillColor: KitColors.card,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 12.h),
          border: _searchBorder(KitColors.line),
          enabledBorder: _searchBorder(KitColors.line),
          focusedBorder: _searchBorder(
            AppColors.accentCyan.withValues(alpha: 0.6),
          ),
        ),
      ),
    );
  }

  OutlineInputBorder _searchBorder(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14.r),
    borderSide: BorderSide(color: color),
  );

  Widget _buildSampleNotice() {
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 2.h, 16.w, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 1.h),
            child: Icon(
              Icons.info_outline_rounded,
              size: 16.r,
              color: KitTone.warn.color,
            ),
          ),
          SizedBox(width: 8.w),
          Expanded(
            child: Text(
              context.tr('tutorial_sample_notice'),
              style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChips() {
    Widget row(List<Widget> chips) => SizedBox(
      height: 44.h,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 16.w),
        children: chips,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row([
          _buildFilterChip(context.tr('all'), selectedFilter == 'All', () {
            setState(() => selectedFilter = 'All');
          }),
          _buildFilterChip('P0420', selectedFilter == 'P0420', () {
            setState(() => selectedFilter = 'P0420');
          }),
          _buildFilterChip('P0301', selectedFilter == 'P0301', () {
            setState(() => selectedFilter = 'P0301');
          }),
          _buildFilterChip(
            context.tr('tutorial_filter_general'),
            selectedFilter == 'General',
            () => setState(() => selectedFilter = 'General'),
          ),
        ]),
        row([
          _buildFilterChip(
            context.tr('all_levels'),
            selectedDifficulty == 'All',
            () => setState(() => selectedDifficulty = 'All'),
          ),
          for (final level in const ['Beginner', 'Intermediate', 'Advanced'])
            _buildFilterChip(
              _difficultyLabel(level),
              selectedDifficulty == level,
              () => setState(() => selectedDifficulty = level),
            ),
        ]),
      ],
    );
  }

  /// Selectable chip: soft cyan when selected, neutral grey otherwise.
  Widget _buildFilterChip(String label, bool isSelected, VoidCallback onTap) {
    final tone = isSelected ? KitTone.cyan : KitTone.neutral;
    return Padding(
      padding: EdgeInsetsDirectional.only(end: 8.w),
      child: Center(
        child: Semantics(
          button: true,
          selected: isSelected,
          child: Material(
            color: tone.soft,
            shape: StadiumBorder(
              side: BorderSide(
                color: isSelected
                    ? AppColors.accentCyan.withValues(alpha: 0.45)
                    : AppColors.transparent,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 7.h),
                child: Text(
                  label,
                  style: AppTextStyles.label.copyWith(
                    fontWeight: FontWeight.w600,
                    color: isSelected ? tone.color : AppColors.textLight,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTutorialsList() {
    final filtered = filteredTutorials;

    if (filtered.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(24.r),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72.r,
                height: 72.r,
                decoration: BoxDecoration(
                  color: KitTone.cyan.soft,
                  borderRadius: BorderRadius.circular(22.r),
                ),
                child: Icon(
                  Icons.video_library_outlined,
                  size: 36.r,
                  color: AppColors.accentCyan,
                ),
              ),
              SizedBox(height: 14.h),
              Text(
                context.tr('no_tutorials_found'),
                textAlign: TextAlign.center,
                style: AppTextStyles.title,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 24.h),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        return _buildTutorialCard(filtered[index], index);
      },
    );
  }

  Widget _buildTutorialCard(Map<String, dynamic> tutorial, int index) {
    final difficulty = tutorial['difficulty'] as String? ?? '';
    final bookmarked = tutorial['bookmarked'] as bool? ?? false;
    final tone = tutorial['tone'] as KitTone? ?? KitTone.cyan;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 300 + (index * 100)),
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 16 * (1 - value)),
            child: child,
          ),
        );
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: 10.h),
        child: KitCard(
          padding: EdgeInsetsDirectional.fromSTEB(10.r, 10.r, 4.r, 10.r),
          onTap: () {
            Navigator.pushNamed(
              context,
              AppRoutes.videoPlayer,
              arguments: _playerArgs(tutorial),
            );
          },
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TutorialThumb(
                tone: tone,
                duration: _durationLabel(tutorial['duration'] as String?),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _title(tutorial),
                      style: AppTextStyles.body.copyWith(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(height: 6.h),
                    Wrap(
                      spacing: 6.w,
                      runSpacing: 4.h,
                      children: [
                        KitChip(
                          tutorial['code'] == 'General'
                              ? context.tr('tutorial_filter_general')
                              : tutorial['code'] as String? ?? '—',
                          tone: KitTone.cyan,
                        ),
                        KitChip(
                          _difficultyLabel(difficulty),
                          tone: _difficultyTone(difficulty),
                        ),
                      ],
                    ),
                    SizedBox(height: 8.h),
                    Wrap(
                      spacing: 12.w,
                      runSpacing: 4.h,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _meta(
                          Icons.star_rounded,
                          KitTone.warn.color,
                          (tutorial['rating'] ?? '—').toString(),
                        ),
                        _meta(
                          Icons.visibility_outlined,
                          AppColors.textSecondary,
                          tutorial['views'] as String? ?? '—',
                        ),
                        Text(
                          context.tr(tutorial['costKey'] as String),
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                            color: KitTone.ok.color,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      context
                          .tr('tutorial_by')
                          .replaceAll(
                            '{name}',
                            context.tr('tutorial_sample_author'),
                          ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.tr('save'),
                isSelected: bookmarked,
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  setState(() => tutorial['bookmarked'] = !bookmarked);
                },
                icon: Icon(
                  bookmarked ? Icons.bookmark : Icons.bookmark_border,
                  color: bookmarked
                      ? AppColors.accentCyan
                      : AppColors.textSecondary,
                  size: 22.r,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _meta(IconData icon, Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14.r, color: color),
        SizedBox(width: 3.w),
        Text(
          text,
          textDirection: TextDirection.ltr,
          style: AppTextStyles.caption.copyWith(
            fontSize: 12.sp,
            color: AppColors.textLight,
          ),
        ),
      ],
    );
  }

  String _difficultyLabel(String difficulty) {
    switch (difficulty) {
      case 'Beginner':
        return context.tr('difficulty_beginner');
      case 'Intermediate':
        return context.tr('difficulty_intermediate');
      case 'Advanced':
        return context.tr('difficulty_advanced');
      default:
        return difficulty;
    }
  }

  /// Localizes mock durations such as "15 min".
  String _durationLabel(String? duration) {
    if (duration == null) return '—';
    final m = RegExp(r'^(\d+) min$').firstMatch(duration);
    return m == null
        ? duration
        : context.tr('minutes_n').replaceAll('{n}', m.group(1)!);
  }

  KitTone _difficultyTone(String difficulty) => switch (difficulty) {
    'Beginner' => KitTone.ok,
    'Intermediate' => KitTone.warn,
    'Advanced' => KitTone.orange,
    _ => KitTone.cyan,
  };
}
