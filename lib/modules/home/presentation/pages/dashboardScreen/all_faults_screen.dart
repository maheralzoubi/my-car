import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/ai_mechanic_service.dart';
import '../../../../../core/services/dtc_part_guide.dart';
import '../../../../../core/services/dtc_repository.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import '../aiMechanicScreen/module_chat.dart';
import '../diagnosticCodesScreen/open_code_detail.dart';

/// Every fault the dashboard counted, in one list: the engine's codes from
/// the standard scan, then each module's own (ABS, airbag…). Tapping one
/// opens its illustrated explanation.
///
/// Codes are given as the scans return them: a leading `~` marks one that
/// is not confirmed yet.
class AllFaultsScreen extends StatefulWidget {
  const AllFaultsScreen({
    super.key,
    required this.engineCodes,
    required this.moduleCodes,
    this.vin,
    this.repository,
  });

  /// From the standard scan (modes 03 and 07).
  final List<String> engineCodes;

  /// From each module that was read; modules with no codes may be absent.
  final Map<VehicleModule, List<String>> moduleCodes;

  /// The car's VIN, when it gave one: names its maker.
  final String? vin;

  /// Where descriptions come from (replaceable in tests).
  final DtcRepository? repository;

  @override
  State<AllFaultsScreen> createState() => _AllFaultsScreenState();
}

/// One fault, with where it was read from (null: the standard scan).
class _Fault {
  const _Fault(this.code, this.pending, this.module);

  /// Without the pending mark.
  final String code;
  final bool pending;
  final VehicleModule? module;
}

class _AllFaultsScreenState extends State<AllFaultsScreen> {
  late final DtcRepository _repo = widget.repository ?? DtcRepository();

  /// Descriptions of the SAE codes, in the UI language, as they arrive.
  final Map<String, String> _descriptions = {};
  bool _loaded = false;

  /// [codes] without their pending mark, each once.
  static List<_Fault> _faults(List<String> codes, VehicleModule? module) {
    final seen = <String>{};
    final out = <_Fault>[];
    for (final raw in codes) {
      final pending = raw.startsWith('~');
      final code = pending ? raw.substring(1) : raw;
      if (code.isEmpty || !seen.add(code)) continue;
      out.add(_Fault(code, pending, module));
    }
    return out;
  }

  late final List<_Fault> _engine = _faults(widget.engineCodes, null);

  late final Map<VehicleModule, List<_Fault>> _modules = () {
    final out = <VehicleModule, List<_Fault>>{};
    for (final m in VehicleModule.values) {
      final list = _faults(widget.moduleCodes[m] ?? const [], m);
      if (list.isNotEmpty) out[m] = list;
    }
    return out;
  }();

  List<_Fault> get _all => [..._engine, ..._modules.values.expand((l) => l)];

  String? get _makerId => OBDService.instance.profileFor(widget.vin)?.id;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _loadDescriptions(Localizations.localeOf(context).languageCode);
    }
  }

  Future<void> _loadDescriptions(String lang) async {
    for (final f in _all) {
      if (!hasCodeDetail(f.code) || _descriptions.containsKey(f.code)) continue;
      String? d;
      try {
        d = await _repo.getDtcDescription(f.code, languageCode: lang);
      } catch (_) {
        // No description: the row still opens the explanation.
      }
      if (!mounted) return;
      if (d != null && d.isNotEmpty) {
        final text = d;
        setState(() => _descriptions[f.code] = text);
      }
    }
  }

  /// What a row says under its code: the description, or — for a maker's
  /// own number — whose number it is and the system it came from.
  String _summary(_Fault f) {
    final d = _descriptions[f.code];
    if (d != null) return d;
    if (hasCodeDetail(f.code)) return context.tr('dtc_no_description');
    final lang = Localizations.localeOf(context).languageCode;
    final make = AiVehicle.of(widget.vin).make ?? context.tr('deep_the_maker');
    final title = context
        .tr('deep_maker_code_title')
        .replaceAll('{make}', make);
    final module = f.module;
    if (module == null) return title;
    return '$title — ${DtcPartGuide.ofModule(module).name.of(lang)}';
  }

  void _open(_Fault f) {
    openCodeDetail(
      context,
      code: f.code,
      description: _summary(f),
      pending: f.pending,
      module: f.module,
      maker: _makerId,
    );
  }

  void _askAi() {
    openModuleChat(context, widget.vin, [
      for (final f in _all)
        AiCode(
          f.code,
          module: f.module?.name,
          pending: f.pending,
          description: _descriptions[f.code],
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(12.w, 8.h, 20.w, 12.h),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.arrow_back, size: 22.r),
                      tooltip: context.tr('back'),
                      onPressed: () => Navigator.pop(context),
                      style: IconButton.styleFrom(
                        foregroundColor: AppColors.accentCyan,
                        backgroundColor: KitColors.card,
                        minimumSize: const Size.square(44),
                        side: const BorderSide(color: KitColors.line),
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: KitHeader(
                        context.tr('faults_all_title'),
                        subtitle: all.isEmpty
                            ? null
                            : all.length == 1
                            ? context.tr('faults_all_sub_one')
                            : context
                                  .tr('faults_all_sub_n')
                                  .replaceAll('{n}', '${all.length}'),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: all.isEmpty
                    ? Center(
                        child: Text(
                          context.tr('faults_all_none'),
                          style: AppTextStyles.caption,
                        ),
                      )
                    : ListView(
                        padding: EdgeInsets.fromLTRB(20.w, 4.h, 20.w, 24.h),
                        children: [
                          if (_engine.isNotEmpty)
                            ..._group(
                              context.tr('faults_all_engine'),
                              Icons.settings_outlined,
                              _engine,
                            ),
                          for (final e in _modules.entries)
                            ..._group(
                              moduleLabel(context, e.key),
                              Icons.memory_rounded,
                              e.value,
                            ),
                          SizedBox(height: 4.h),
                          KitButton(
                            label: context.tr('ask_ai_codes'),
                            icon: Icons.auto_awesome_rounded,
                            variant: KitButtonVariant.ghost,
                            onPressed: _askAi,
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _group(String title, IconData icon, List<_Fault> faults) => [
    Padding(
      padding: EdgeInsetsDirectional.only(start: 4.w, bottom: 10.h),
      child: Row(
        children: [
          Icon(icon, size: 18.r, color: AppColors.textSecondary),
          SizedBox(width: 8.w),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: AppTextStyles.title.copyWith(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          KitChip('${faults.length}'),
        ],
      ),
    ),
    for (final f in faults)
      Padding(
        padding: EdgeInsets.only(bottom: 10.h),
        child: _row(f),
      ),
    SizedBox(height: 12.h),
  ];

  Widget _row(_Fault f) {
    final tone = f.pending ? KitTone.warn : KitTone.orange;
    return Material(
      color: KitColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16.r),
        side: const BorderSide(color: KitColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('fault_${f.module?.name ?? 'engine'}_${f.code}'),
        onTap: () => _open(f),
        child: Padding(
          padding: EdgeInsets.all(14.r),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        f.code,
                        textDirection: TextDirection.ltr,
                        style: AppTextStyles.headline.copyWith(
                          fontSize: 18.sp,
                          color: tone.color,
                        ),
                      ),
                    ),
                  ),
                  if (f.pending) ...[
                    SizedBox(width: 8.w),
                    KitChip(
                      context.tr('dtc_pending'),
                      tone: KitTone.warn,
                      icon: Icons.hourglass_top_rounded,
                    ),
                  ],
                ],
              ),
              SizedBox(height: 6.h),
              Text(
                _summary(f),
                style: AppTextStyles.label.copyWith(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w400,
                  height: 1.5,
                  color: AppColors.textLight,
                ),
              ),
              SizedBox(height: 10.h),
              Row(
                children: [
                  Icon(
                    Icons.image_search_outlined,
                    size: 16.r,
                    color: AppColors.accentCyan,
                  ),
                  SizedBox(width: 6.w),
                  Flexible(
                    child: Text(
                      context.tr('dtc_guide_open'),
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.accentCyan,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16.r,
                    color: AppColors.accentCyan,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
