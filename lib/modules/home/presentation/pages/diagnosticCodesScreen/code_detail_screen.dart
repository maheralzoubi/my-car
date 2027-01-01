import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/dtc_advice.dart';
import '../../../../../core/services/obd_modules.dart' show VehicleModule;
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import 'dtc_code_info.dart';
import 'dtc_guide_section.dart';
import 'freeze_frame_info.dart';

class CodeDetailScreen extends StatefulWidget {
  const CodeDetailScreen({super.key, required this.code});

  /// Route arguments: `code`, `title`, `description`, `system`, `severity`
  /// (+ optional `title_ar`, `description_ar`, `system_ar`) and `pending`
  /// (true for a mode-07 code the ECU has not confirmed yet), and when
  /// known `cleared_at` (ISO time the code was last cleared — it came back
  /// since) and `freeze_frame` (the adapter's mode-02 readings, English
  /// keys). A fault opened from a module's deep check also carries
  /// `module` (a [VehicleModule] name): its code may be the maker's own
  /// numbering, which only that module's system can explain.
  final Map<String, dynamic> code;

  @override
  State<CodeDetailScreen> createState() => _CodeDetailScreenState();
}

class _CodeDetailScreenState extends State<CodeDetailScreen> {
  /// Severity → design tone: critical = red, warning = yellow, info = cyan;
  /// anything else stays neutral grey so it never passes for a severity.
  KitTone get _tone => switch (widget.code['severity']) {
    'critical' => KitTone.crit,
    'warning' => KitTone.warn,
    'info' => KitTone.cyan,
    _ => KitTone.neutral,
  };

  Color getSeverityColor() => _tone.color;

  IconData get _severityIcon => switch (widget.code['severity']) {
    'critical' => Icons.error_outline_rounded,
    'warning' => Icons.warning_amber_rounded,
    _ => Icons.info_outline_rounded,
  };

  // ── Argument accessors ────────────────────────────────────────────────────

  bool get _isArabic => Localizations.localeOf(context).languageCode == 'ar';

  /// The localized field [key], falling back to the English one.
  String? _field(String key) {
    final v = _isArabic
        ? (widget.code['${key}_ar'] ?? widget.code[key])
        : widget.code[key];
    final s = (v as String?)?.trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  String? get _codeStr {
    final raw = (widget.code['code'] as String?)?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw.startsWith('~') ? raw.substring(1) : raw;
  }

  /// null when the caller did not say (e.g. opened from a lookup).
  bool? get _isPending => widget.code['pending'] as bool?;

  /// When the code was last cleared, if it came back since.
  DateTime? get _clearedAt {
    final raw = widget.code['cleared_at'];
    return raw is String ? DateTime.tryParse(raw) : null;
  }

  Map<String, String> get _freezeFrame {
    final raw = widget.code['freeze_frame'];
    if (raw is! Map) return const {};
    return {for (final e in raw.entries) '${e.key}': '${e.value}'};
  }

  String get _title => _field('title') ?? '—';

  /// The description, unless it only repeats the title.
  String? get _description {
    final d = _field('description');
    if (d == null) return _field('title') == null ? '—' : null;
    return d == _field('title') ? null : d;
  }

  DtcCodeInfo get _info => DtcCodeInfo(_codeStr ?? '');

  /// The module a deep check read this fault from, if it came from one.
  VehicleModule? get _module {
    final raw = widget.code['module'];
    return raw is String ? VehicleModule.values.asNameMap()[raw] : null;
  }

  /// Whether the solution screen has anything to say about this code.
  bool get _hasAdvice => DtcAdvice.lookup(_codeStr ?? '') != null;

  // ── Share ─────────────────────────────────────────────────────────────────

  Future<void> _share(BuildContext buttonContext) async {
    final code = _codeStr ?? context.tr('diagnostic_code_fallback');
    final info = _info;
    final buf = StringBuffer('$code — $_title');
    final desc = _description;
    if (desc != null && desc != '—') buf.write('\n$desc');
    if (info.categoryKey != null) {
      buf.write(
        '\n${context.tr('dtc_category_label')}: '
        '${context.tr(info.categoryKey!)}',
      );
    }
    if (info.typeKey != null) {
      buf.write(
        '\n${context.tr('dtc_type_label')}: '
        '${context.tr(info.typeKey!)}',
      );
    }
    if (info.subsystemKey != null) {
      buf.write(
        '\n${context.tr('dtc_subsystem_label')}: '
        '${context.tr(info.subsystemKey!)}',
      );
    }
    if (_isPending != null) {
      buf.write(
        '\n${context.tr('dtc_status_label')}: ${context.tr(_isPending! ? 'dtc_status_pending' : 'dtc_status_confirmed')}',
      );
    }
    buf.write('\n\n${context.tr('report_generated_by')}');

    final box = buttonContext.findRenderObject() as RenderBox?;
    await Share.share(
      buf.toString(),
      subject: '$code — $_title',
      sharePositionOrigin: box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size,
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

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
                  padding: EdgeInsets.fromLTRB(20.w, 4.h, 20.w, 24.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildCodeCard(),
                      if (_info.isValid || _module != null) ...[
                        SizedBox(height: 22.h),
                        DtcGuideSection(
                          code: _info.code,
                          module: _module,
                          maker: widget.code['maker'] is String
                              ? widget.code['maker'] as String
                              : null,
                        ),
                      ],
                      SizedBox(height: 22.h),
                      _buildDetailsSection(),
                      if (_freezeFrame.isNotEmpty) ...[
                        SizedBox(height: 22.h),
                        _buildFreezeFrame(),
                      ],
                      SizedBox(height: 22.h),
                      _buildNextSteps(),
                      if (_hasAdvice) ...[
                        SizedBox(height: 24.h),
                        _buildActionButton(),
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

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsets.fromLTRB(12.w, 8.h, 12.w, 12.h),
      child: Row(
        children: [
          _HeaderButton(
            icon: Icons.arrow_back,
            tooltip: context.tr('back'),
            onPressed: () => Navigator.pop(context),
          ),
          SizedBox(width: 10.w),
          Expanded(child: KitHeader(context.tr('code_details'))),
          SizedBox(width: 10.w),
          Builder(
            builder: (buttonContext) => _HeaderButton(
              icon: Icons.share,
              tooltip: context.tr('share_code'),
              onPressed: () => _share(buttonContext),
            ),
          ),
        ],
      ),
    );
  }

  /// Hero card: the code (LTR, in its severity color), system and pending
  /// chips, then the title and description.
  Widget _buildCodeCard() {
    final tone = _tone;
    final system = _field('system') ?? '—';
    final description = _description;
    return KitCard(
      accent: tone == KitTone.neutral ? null : tone.solid,
      padding: EdgeInsets.all(20.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _codeStr ?? '—',
                      textDirection: TextDirection.ltr,
                      style: AppTextStyles.display.copyWith(
                        fontSize: 30.sp,
                        fontWeight: FontWeight.w800,
                        color: getSeverityColor(),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: 12.w),
              KitIconBadge(_severityIcon, tone: tone, size: 44, bordered: true),
            ],
          ),
          SizedBox(height: 10.h),
          Wrap(
            spacing: 6.w,
            runSpacing: 6.h,
            children: [
              KitChip(system),
              if (_isPending == true)
                KitChip(
                  context.tr('dtc_pending'),
                  tone: KitTone.cyan,
                  icon: Icons.hourglass_top_rounded,
                ),
            ],
          ),
          SizedBox(height: 16.h),
          Text(_title, style: AppTextStyles.title),
          if (description != null) ...[
            SizedBox(height: 8.h),
            Text(
              description,
              style: AppTextStyles.body.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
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

  /// Facts derived from the code itself (SAE J2012 structure) plus the
  /// status reported by the ECU — nothing guessed about the root cause.
  Widget _buildDetailsSection() {
    final info = _info;
    final pending = _isPending;
    final rows = <Widget>[
      _detailRow(
        _severityIcon,
        _tone,
        context.tr('severity_label'),
        context
            .tr('severity_${widget.code['severity'] as String? ?? 'info'}')
            .toUpperCase(),
        valueColor: getSeverityColor(),
      ),
      if (_clearedAt != null)
        _detailRow(
          Icons.replay_rounded,
          KitTone.crit,
          context.tr('dtc_returned_label'),
          context
              .tr('dtc_returned_value')
              .replaceAll(
                '{date}',
                MaterialLocalizations.of(context).formatMediumDate(_clearedAt!),
              ),
          valueColor: KitTone.crit.color,
        ),
      if (pending != null)
        _detailRow(
          pending ? Icons.hourglass_top_rounded : Icons.push_pin_outlined,
          pending ? KitTone.cyan : KitTone.neutral,
          context.tr('dtc_status_label'),
          context.tr(pending ? 'dtc_status_pending' : 'dtc_status_confirmed'),
          valueColor: pending ? KitTone.cyan.color : null,
        ),
      if (info.categoryKey != null)
        _detailRow(
          Icons.directions_car_outlined,
          KitTone.cyan,
          context.tr('dtc_category_label'),
          context.tr(info.categoryKey!),
        ),
      if (info.typeKey != null)
        _detailRow(
          info.isManufacturerSpecific
              ? Icons.factory_outlined
              : Icons.menu_book_outlined,
          KitTone.cyan,
          context.tr('dtc_type_label'),
          context.tr(info.typeKey!),
        ),
      if (info.subsystemKey != null)
        _detailRow(
          Icons.manage_search_rounded,
          KitTone.cyan,
          context.tr('dtc_subsystem_label'),
          context.tr(info.subsystemKey!),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context.tr('what_this_means')),
        KitCard(
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 4.h),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: KitColors.line),
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _detailRow(
    IconData icon,
    KitTone tone,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return MergeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 12.h),
        child: Row(
          children: [
            KitIconBadge(icon, tone: tone),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KitCaption(label),
                  SizedBox(height: 2.h),
                  Text(
                    value,
                    style: AppTextStyles.label.copyWith(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w600,
                      color: valueColor ?? AppColors.textLight,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The readings stored when the fault was set, and what they say about
  /// the moment it happened (engine cold, idling, at highway speed…).
  Widget _buildFreezeFrame() {
    final frame = _freezeFrame;
    final hints = freezeFrameHints(frame);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context.tr('ff_section_title')),
        KitCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('ff_section_sub'),
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              SizedBox(height: 10.h),
              Wrap(
                spacing: 6.w,
                runSpacing: 6.h,
                children: [
                  for (final e in frame.entries)
                    KitChip(
                      '${freezeFrameLabel(e.key, context.tr)}  '
                      '${freezeFrameLtr(freezeFrameValue(e.value, context.tr), rtl)}',
                    ),
                ],
              ),
              for (final h in hints) ...[
                SizedBox(height: 10.h),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: 2.h),
                      child: Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 18.r,
                        color: AppColors.accentCyan,
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Text(
                        context.tr(h),
                        style: AppTextStyles.label.copyWith(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w400,
                          height: 1.5,
                          color: AppColors.textLight,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static bool _warnStep(String key) =>
      key == 'dtc_step_stop' || key == 'dtc_step_returned';

  Widget _buildNextSteps() {
    final steps = _info.nextStepKeys(
      isPending: _isPending ?? false,
      returned: _clearedAt != null,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context.tr('dtc_next_steps')),
        KitCard(
          child: Column(
            children: [
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: i == steps.length - 1 ? 0 : 12.h,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(top: 2.h),
                        child: Icon(
                          _warnStep(steps[i])
                              ? Icons.warning_amber_rounded
                              : Icons.check_circle_outline_rounded,
                          size: 18.r,
                          color: _warnStep(steps[i])
                              ? KitTone.warn.color
                              : AppColors.accentCyan,
                        ),
                      ),
                      SizedBox(width: 10.w),
                      Expanded(
                        child: Text(
                          context.tr(steps[i]),
                          style: AppTextStyles.label.copyWith(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w400,
                            height: 1.5,
                            color: _warnStep(steps[i])
                                ? KitTone.warn.color
                                : AppColors.textLight,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActionButton() {
    return KitButton(
      label: context.tr('view_solution'),
      icon: Icons.build_outlined,
      onPressed: () {
        Navigator.pushNamed(
          context,
          AppRoutes.solution,
          arguments: widget.code,
        );
      },
    );
  }
}

/// 44px round icon button on the card color (back / share).
class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 22.r),
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: AppColors.accentCyan,
        backgroundColor: KitColors.card,
        minimumSize: const Size.square(44),
        side: const BorderSide(color: KitColors.line),
      ),
    );
  }
}
