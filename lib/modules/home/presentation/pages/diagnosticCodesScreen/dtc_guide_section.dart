import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/dtc_advice.dart';
import '../../../../../core/services/dtc_part_guide.dart';
import '../../../../../core/services/obd_modules.dart' show VehicleModule;
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';

/// The illustrated explanation of one trouble code: drawings of the part,
/// what it does, what went wrong, what the driver may notice, what happens
/// if it is left, and where the part sits on the car.
///
/// For a code whose exact part is not known (manufacturer-controlled, or no
/// group of its own) it explains the system only and says so. With
/// [module] — the module a deep check read the fault from — that system is
/// the module's, and even a maker's own numbering gets an explanation.
/// Without it, a malformed code renders nothing.
class DtcGuideSection extends StatelessWidget {
  const DtcGuideSection({
    super.key,
    required this.code,
    this.module,
    this.maker,
  });

  final String code;

  /// The car's maker (a `VehicleProfile.id`), when known: its own common
  /// causes for this code are listed first.
  final String? maker;

  /// The module the fault was read from, when it came from a deep check.
  final VehicleModule? module;

  @override
  Widget build(BuildContext context) {
    final found = DtcPartGuide.lookup(code, module: module);
    if (found == null) return const SizedBox.shrink();
    final guide = found.guide;
    final lang = Localizations.localeOf(context).languageCode;
    // The likely causes, when the code has a group of its own. At the
    // general level they would only repeat the system's description.
    final advice = found.match == DtcAdviceMatch.general
        ? null
        : DtcAdvice.lookup(code, maker: maker);
    final makerName = DtcAdvice.makerName(advice?.maker);
    final makerCauses = makerName == null
        ? const <Bi>[]
        : advice!.makerCauses;

    return Column(
      key: const Key('dtc_guide_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(context.tr('dtc_guide_title')),
        KitCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (found.match == DtcAdviceMatch.general) ...[
                _Notice(
                  context.tr('dtc_guide_general'),
                  tone: KitTone.cyan,
                  icon: Icons.info_outline_rounded,
                ),
                SizedBox(height: 14.h),
              ],
              Text(
                guide.name.of(lang),
                key: const Key('dtc_guide_name'),
                style: AppTextStyles.title.copyWith(fontSize: 17.sp),
              ),
              for (final figure in guide.figures) ...[
                SizedBox(height: 14.h),
                _Figure(figure: figure, lang: lang),
              ],
              SizedBox(height: 8.h),
              Text(
                context.tr('dtc_guide_illustration'),
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
              SizedBox(height: 18.h),
              _Block(
                icon: Icons.settings_outlined,
                title: context.tr('dtc_guide_what'),
                child: _Body(guide.what.of(lang)),
              ),
              SizedBox(height: 16.h),
              _Block(
                icon: Icons.report_problem_outlined,
                title: context.tr('dtc_guide_fault'),
                child: _Body(guide.fault.of(lang)),
              ),
              if (advice != null) ...[
                SizedBox(height: 16.h),
                _Block(
                  key: const Key('dtc_guide_causes'),
                  icon: Icons.search_rounded,
                  title: context.tr('dtc_guide_causes'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (makerCauses.isNotEmpty) ...[
                        _Tag(
                          context
                              .tr('dtc_advice_maker_causes')
                              .replaceAll('{maker}', makerName!),
                        ),
                        SizedBox(height: 8.h),
                        _Numbered([for (final c in makerCauses) c.of(lang)]),
                        SizedBox(height: 12.h),
                        _Tag(context.tr('dtc_advice_causes_any')),
                        SizedBox(height: 8.h),
                      ],
                      _Numbered([for (final c in advice.causes) c.of(lang)]),
                      SizedBox(height: 8.h),
                      Text(
                        context.tr('dtc_guide_causes_note'),
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              SizedBox(height: 16.h),
              _Block(
                icon: Icons.visibility_outlined,
                title: context.tr('dtc_guide_symptoms'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < guide.symptoms.length; i++)
                      Padding(
                        padding: EdgeInsets.only(top: i == 0 ? 0 : 8.h),
                        child: _Bullet(guide.symptoms[i].of(lang)),
                      ),
                  ],
                ),
              ),
              SizedBox(height: 16.h),
              _Block(
                icon: Icons.hourglass_bottom_rounded,
                title: context.tr('dtc_guide_ignored'),
                child: _Notice(
                  guide.ifIgnored.of(lang),
                  tone: KitTone.warn,
                  icon: Icons.priority_high_rounded,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 22.h),
        _SectionTitle(context.tr('dtc_guide_where')),
        KitCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (guide.zone != null) ...[
                _CarLocation(zone: guide.zone!),
                SizedBox(height: 12.h),
              ],
              _Body(guide.where.of(lang)),
              if (guide.zone != null) ...[
                SizedBox(height: 8.h),
                Text(
                  context.tr('dtc_guide_where_note'),
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 4.w, bottom: 10.h),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: AppTextStyles.title.copyWith(
            fontSize: 16.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// A drawing with its caption; tapping it opens it full screen, where it
/// can be pinched to zoom.
class _Figure extends StatelessWidget {
  const _Figure({required this.figure, required this.lang});

  final DtcFigure figure;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final caption = figure.caption.of(lang);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          image: true,
          label: caption,
          hint: context.tr('dtc_guide_zoom'),
          excludeSemantics: true,
          child: Material(
            color: KitColors.screen,
            borderRadius: BorderRadius.circular(14.r),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: Key('dtc_figure_${figure.name}'),
              onTap: () => _FigureViewer.show(context, figure, caption),
              child: Stack(
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 10,
                    child: Padding(
                      padding: EdgeInsets.all(10.r),
                      child: SvgPicture.asset(figure.asset),
                    ),
                  ),
                  PositionedDirectional(
                    end: 8.r,
                    bottom: 8.r,
                    child: Container(
                      padding: EdgeInsets.all(6.r),
                      decoration: const BoxDecoration(
                        color: KitColors.raised,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.zoom_out_map_rounded,
                        size: 16.r,
                        color: AppColors.accentCyan,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(height: 8.h),
        ExcludeSemantics(
          child: Text(
            caption,
            style: AppTextStyles.label.copyWith(
              fontSize: 13.sp,
              fontWeight: FontWeight.w400,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

/// The drawing on its own, full screen, with pinch-to-zoom.
class _FigureViewer extends StatelessWidget {
  const _FigureViewer({required this.figure, required this.caption});

  final DtcFigure figure;
  final String caption;

  static Future<void> show(
    BuildContext context,
    DtcFigure figure,
    String caption,
  ) {
    return showDialog<void>(
      context: context,
      builder: (_) => _FigureViewer(figure: figure, caption: caption),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      key: const Key('dtc_figure_viewer'),
      backgroundColor: KitColors.screen,
      child: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: EdgeInsets.all(8.r),
                child: IconButton(
                  icon: Icon(Icons.close_rounded, size: 24.r),
                  tooltip: context.tr('close'),
                  onPressed: () => Navigator.pop(context),
                  style: IconButton.styleFrom(
                    foregroundColor: AppColors.accentCyan,
                    backgroundColor: KitColors.card,
                    minimumSize: const Size.square(44),
                    side: const BorderSide(color: KitColors.line),
                  ),
                ),
              ),
            ),
            Expanded(
              child: InteractiveViewer(
                maxScale: 5,
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12.w),
                    child: AspectRatio(
                      aspectRatio: 16 / 10,
                      child: SvgPicture.asset(
                        figure.asset,
                        semanticsLabel: caption,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 20.h),
              child: Text(
                caption,
                textAlign: TextAlign.center,
                style: AppTextStyles.body.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The side view of a car with the part's usual place marked.
class _CarLocation extends StatelessWidget {
  const _CarLocation({required this.zone});

  final DtcZone zone;

  @override
  Widget build(BuildContext context) {
    final dot = 26.r;
    return Semantics(
      image: true,
      label: context.tr('dtc_guide_where'),
      excludeSemantics: true,
      child: Container(
        key: Key('dtc_zone_${zone.name}'),
        decoration: BoxDecoration(
          color: KitColors.screen,
          borderRadius: BorderRadius.circular(14.r),
        ),
        padding: EdgeInsets.all(10.r),
        child: AspectRatio(
          aspectRatio: DtcZone.carAspect,
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(child: SvgPicture.asset(DtcZone.carAsset)),
                for (final s in zone.spots)
                  Positioned(
                    left: s.x * box.maxWidth - dot / 2,
                    top: s.y * box.maxHeight - dot / 2,
                    width: dot,
                    height: dot,
                    child: const _Marker(),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A sand dot in a soft ring.
class _Marker extends StatelessWidget {
  const _Marker();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.accentOrange.withValues(alpha: 0.22),
        border: Border.all(color: AppColors.accentOrange, width: 1.5),
      ),
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.38,
          heightFactor: 0.38,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accentOrange,
            ),
          ),
        ),
      ),
    );
  }
}

/// A small heading with an icon, then its content.
class _Block extends StatelessWidget {
  const _Block({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 18.r, color: AppColors.accentCyan),
            SizedBox(width: 8.w),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  style: AppTextStyles.label.copyWith(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accentCyan,
                  ),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 8.h),
        child,
      ],
    );
  }
}

/// A small label above a list.
class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTextStyles.caption.copyWith(
        fontWeight: FontWeight.w700,
        color: AppColors.textSecondary,
      ),
    );
  }
}

/// Numbered lines, most likely first.
class _Numbered extends StatelessWidget {
  const _Numbered(this.items);

  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 22.w,
                  child: Text(
                    '${i + 1}.',
                    style: AppTextStyles.label.copyWith(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                      height: 1.6,
                      color: AppColors.accentOrange,
                    ),
                  ),
                ),
                Expanded(child: _Body(items[i])),
              ],
            ),
          ),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTextStyles.label.copyWith(
        fontSize: 14.sp,
        fontWeight: FontWeight.w400,
        height: 1.6,
        color: AppColors.textLight,
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          // Half the first line's height (14sp × 1.6), less half the dot.
          padding: EdgeInsets.only(top: 14.sp * 0.8 - 3.r),
          child: Container(
            width: 6.r,
            height: 6.r,
            decoration: const BoxDecoration(
              color: AppColors.accentOrange,
              shape: BoxShape.circle,
            ),
          ),
        ),
        SizedBox(width: 10.w),
        Expanded(child: _Body(text)),
      ],
    );
  }
}

/// A tinted callout.
class _Notice extends StatelessWidget {
  const _Notice(this.text, {required this.tone, required this.icon});

  final String text;
  final KitTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(12.r),
      decoration: BoxDecoration(
        color: tone.soft,
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18.r, color: tone.color),
          SizedBox(width: 10.w),
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.label.copyWith(
                fontSize: 14.sp,
                fontWeight: FontWeight.w500,
                height: 1.5,
                color: tone.color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
