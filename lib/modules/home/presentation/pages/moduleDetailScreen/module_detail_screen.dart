import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_routes.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/ai_mechanic_service.dart';
import '../../../../../core/services/dtc_repository.dart';
import '../../../../../core/services/obd_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import '../aiMechanicScreen/module_chat.dart';
import '../diagnosticCodesScreen/open_code_detail.dart';

/// Deep check of one module (airbag, ABS, steering, body…): what it is,
/// every fault it holds with its full status, every part it watches and
/// how each is doing, and the conditions each fault was recorded under.
///
/// Read-only by design. In particular nothing here can fire, test or reset
/// an airbag, or read a crash record: those are not offered at all.
class ModuleDetailScreen extends StatefulWidget {
  const ModuleDetailScreen({
    super.key,
    required this.module,
    required this.title,
    this.vin,
    this.extraModules = const [],
  });

  final VehicleModule module;

  /// Other modules that keep faults of this lamp, read after [module] and
  /// shown below it — on BMW the central crash sensor (ICM) keeps airbag
  /// faults the airbag module itself does not have.
  final List<VehicleModule> extraModules;

  /// The lamp's own label ("Airbag", "ABS"…), already translated.
  final String title;

  /// The car's VIN, when it gave one (else the maker the driver chose).
  final String? vin;

  @override
  State<ModuleDetailScreen> createState() => _ModuleDetailScreenState();
}

class _ModuleDetailScreenState extends State<ModuleDetailScreen> {
  final _repo = DtcRepository();
  bool _loading = true;
  ModuleReport? _report;

  /// Reports of [ModuleDetailScreen.extraModules] that could be read.
  List<ModuleReport> _extras = const [];

  /// Descriptions of the five-character codes seen, in the UI language.
  final Map<String, String> _descriptions = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final lang = Localizations.localeOf(context).languageCode;
    final report = await OBDService.instance.inspectModule(
      widget.vin,
      widget.module,
    );
    final extras = <ModuleReport>[];
    for (final m in widget.extraModules) {
      final r = await OBDService.instance.inspectModule(widget.vin, m);
      if (r != null) extras.add(r);
    }
    final codes = {
      for (final rep in [?report, ...extras])
        for (final r in [...rep.faults, ...?rep.monitored])
          if (r.saeCode != null) r.saeCode!,
    };
    for (final c in codes) {
      final d = await _repo.getDtcDescription(c, languageCode: lang);
      if (d != null) _descriptions[c] = d;
    }
    if (!mounted) return;
    setState(() {
      _report = report;
      _extras = extras;
      _loading = false;
    });
  }

  Future<void> _copy() async {
    final all = [?_report, ..._extras];
    if (all.isEmpty) return;
    await Clipboard.setData(
      ClipboardData(text: all.map((r) => r.toText()).join('\n\n')),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.tr('deep_copied'))));
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              _header(),
              Expanded(
                child: _loading
                    ? _busy()
                    : r == null && _extras.isEmpty
                    ? _message(context.tr('deep_unavailable'))
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView(
                          padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 24.h),
                          children: [
                            if (r != null)
                              ..._moduleBody(r)
                            else
                              _message(context.tr('deep_unavailable')),
                            for (final e in _extras) ...[
                              SizedBox(height: 24.h),
                              _extraHeader(e.module),
                              SizedBox(height: 12.h),
                              ..._moduleBody(e),
                            ],
                            if (_allFaults.isNotEmpty) ...[
                              SizedBox(height: 16.h),
                              _explainButton(),
                            ],
                            SizedBox(height: 16.h),
                            _technical(),
                            SizedBox(height: 16.h),
                            KitCaption(context.tr('deep_note')),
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

  Widget _header() => Padding(
    padding: EdgeInsets.fromLTRB(8.w, 8.h, 8.w, 8.h),
    child: Row(
      children: [
        IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: context.tr('back'),
          color: AppColors.accentCyan,
          onPressed: () => Navigator.pop(context),
        ),
        Expanded(
          child: Text(
            context.tr('deep_title').replaceAll('{module}', widget.title),
            style: AppTextStyles.title,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        IconButton(
          icon: const Icon(Icons.refresh_rounded),
          tooltip: context.tr('deep_refresh'),
          color: AppColors.accentCyan,
          onPressed: _loading ? null : _load,
        ),
        IconButton(
          icon: const Icon(Icons.copy_rounded),
          tooltip: context.tr('copy'),
          color: AppColors.accentCyan,
          onPressed: _report == null && _extras.isEmpty ? null : _copy,
        ),
      ],
    ),
  );

  Widget _busy() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(),
        SizedBox(height: 12.h),
        Text(context.tr('deep_reading'), style: AppTextStyles.caption),
      ],
    ),
  );

  Widget _message(String text) => Center(
    child: Padding(
      padding: EdgeInsets.all(24.r),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: AppTextStyles.caption,
      ),
    ),
  );

  /// Everything one module said: summary, identity, faults, the parts it
  /// watches and its snapshots.
  List<Widget> _moduleBody(ModuleReport r) => [
    _summary(r),
    SizedBox(height: 16.h),
    if (r.identity.isNotEmpty) ...[_identity(r), SizedBox(height: 16.h)],
    _faults(r),
    SizedBox(height: 16.h),
    _monitored(r),
  ];

  /// Every report read on this screen: the module, then any extra one.
  List<ModuleReport> get _reports => [?_report, ..._extras];

  /// Every fault on this screen, each with the module it came from.
  List<AiCode> get _allFaults => [
    for (final r in _reports)
      ...moduleAiCodes(r.module, r.faults, descriptions: _descriptions),
  ];

  /// Hands every fault on this screen to the AI mechanic, which starts by
  /// explaining each one in plain words.
  Widget _explainButton() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      KitButton(
        label: context.tr('deep_explain_ai'),
        icon: Icons.auto_awesome_rounded,
        onPressed: () => openModuleChat(context, widget.vin, _allFaults),
      ),
      SizedBox(height: 6.h),
      Text(context.tr('deep_explain_ai_hint'), style: AppTextStyles.caption),
    ],
  );

  /// Addresses and raw snapshots: what a workshop's tool would want, folded
  /// away so the owner is not faced with hex first.
  Widget _technical() => KitCard(
    padding: EdgeInsets.zero,
    child: Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        title: Text(
          context.tr('deep_technical'),
          style: AppTextStyles.label.copyWith(fontWeight: FontWeight.w700),
        ),
        childrenPadding: EdgeInsets.fromLTRB(14.w, 0, 14.w, 14.h),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.tr('deep_technical_hint'), style: AppTextStyles.caption),
          for (final r in _reports) ...[
            SizedBox(height: 10.h),
            SelectableText(
              '${r.module.name}: ${r.address.requestHex} → '
              '${r.address.responseHex}',
              textDirection: TextDirection.ltr,
              style: AppTextStyles.caption.copyWith(fontFamily: 'monospace'),
            ),
            if (r.snapshots.isNotEmpty) ...[
              SizedBox(height: 6.h),
              _snapshots(r),
            ],
          ],
        ],
      ),
    ),
  );

  /// Names a second module and says why it is on this screen.
  Widget _extraHeader(VehicleModule m) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(context.tr('deep_extra_${m.name}'), style: AppTextStyles.title),
      SizedBox(height: 4.h),
      Text(
        context.tr('deep_extra_${m.name}_hint'),
        style: AppTextStyles.caption,
      ),
    ],
  );

  // ── Summary ─────────────────────────────────────────────────────────────

  Widget _summary(ModuleReport r) {
    final silent = r.faultsRefusal != null;
    final active = r.faults.any((f) => f.activeNow || f.lampOn);
    final KitTone tone;
    final String text;
    if (silent) {
      tone = KitTone.neutral;
      text = context.tr('deep_no_answer');
    } else if (active) {
      tone = KitTone.crit;
      text = context
          .tr('deep_faults_active')
          .replaceAll('{n}', '${r.faults.length}');
    } else if (r.faults.isNotEmpty) {
      tone = KitTone.warn;
      text = context
          .tr('deep_faults_stored')
          .replaceAll('{n}', '${r.faults.length}');
    } else {
      tone = KitTone.ok;
      text = context.tr('deep_all_clear');
    }
    return KitCard(
      accent: tone.solid,
      color: Color.alphaBlend(tone.soft, KitColors.card),
      padding: EdgeInsets.all(14.r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: AppTextStyles.label.copyWith(
              color: tone.color,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (silent) ...[
            SizedBox(height: 6.h),
            Text(
              r.faultsRefusal!,
              textDirection: TextDirection.ltr,
              style: AppTextStyles.caption.copyWith(fontFamily: 'monospace'),
            ),
          ],
        ],
      ),
    );
  }

  // ── Identity ────────────────────────────────────────────────────────────

  static const _identityKeys = {
    0xF197: 'deep_id_system',
    0xF187: 'deep_id_part',
    0xF191: 'deep_id_hardware',
    0xF189: 'deep_id_software',
    0xF18A: 'deep_id_supplier',
    0xF18C: 'deep_id_serial',
    0xF190: 'deep_id_vin',
  };

  Widget _identity(ModuleReport r) => _section(context.tr('deep_identity'), [
    Text(context.tr('deep_identity_hint'), style: AppTextStyles.caption),
    SizedBox(height: 6.h),
    for (final e in r.identity.entries)
      Padding(
        padding: EdgeInsets.symmetric(vertical: 3.h),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: Text(
                context.tr(_identityKeys[e.key] ?? 'deep_id_system'),
                style: AppTextStyles.caption,
              ),
            ),
            Expanded(
              flex: 3,
              child: SelectableText(
                e.value,
                textDirection: TextDirection.ltr,
                style: AppTextStyles.label,
              ),
            ),
          ],
        ),
      ),
  ]);

  // ── Faults ──────────────────────────────────────────────────────────────

  Widget _faults(ModuleReport r) => _section(context.tr('deep_faults'), [
    if (r.faultsRefusal == null && r.faults.isNotEmpty) ...[
      Text(context.tr('deep_faults_hint'), style: AppTextStyles.caption),
      SizedBox(height: 4.h),
    ],
    if (r.faultsRefusal != null)
      Text(context.tr('deep_faults_unread'), style: AppTextStyles.caption)
    else if (r.faults.isEmpty)
      Text(context.tr('deep_no_faults'), style: AppTextStyles.caption)
    else
      for (final f in r.faults) _faultRow(r.module, f),
  ]);

  /// Opens the illustrated explanation of [f]. Its code may be the maker's
  /// own numbering, so the module it was read from goes along: the details
  /// screen then explains that module's system.
  void _openFault(VehicleModule module, DtcRecord f) {
    final lang = Localizations.localeOf(context).languageCode;
    // Six bare hex digits are a maker's fault number even when they happen
    // to begin like an SAE code ("C0FFEE"): show them whole, never cut to
    // five characters.
    final ownNumbering = RegExp(r'^[0-9A-F]{6}$').hasMatch(f.code);
    final sae = ownNumbering || !hasCodeDetail(f.saeCode ?? '')
        ? null
        : f.saeCode;
    final title =
        _descriptions[f.saeCode] ??
        context.tr('deep_maker_code_title').replaceAll('{make}', _make);
    final failure = failureTypeText(f.failureType, lang);
    Navigator.pushNamed(
      context,
      AppRoutes.codeDetail,
      arguments: <String, dynamic>{
        'code': sae ?? f.code,
        'title': title,
        'title_ar': title,
        'description': failure ?? title,
        'description_ar': failure ?? title,
        'severity': sae != null
            ? dtcSeverityFor(sae)
            : (f.activeNow || f.lampOn ? 'warning' : 'info'),
        'system': widget.title,
        'system_ar': widget.title,
        'pending': f.pending && !f.confirmed,
        'module': module.name,
      },
    );
  }

  Widget _faultRow(VehicleModule module, DtcRecord f) {
    final lang = Localizations.localeOf(context).languageCode;
    final ftb = failureTypeText(f.failureType, lang);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: Key('deep_fault_${module.name}_${f.code}'),
        borderRadius: BorderRadius.circular(10.r),
        onTap: () => _openFault(module, f),
        child: _faultBody(f, ftb),
      ),
    );
  }

  Widget _faultBody(DtcRecord f, String? ftb) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            f.code,
            textDirection: TextDirection.ltr,
            style: AppTextStyles.label.copyWith(fontWeight: FontWeight.w700),
          ),
          if (_descriptions[f.saeCode] != null)
            Text(_descriptions[f.saeCode]!, style: AppTextStyles.caption)
          else
            Text(
              context
                  .tr(f.saeCode == null ? 'deep_maker_code' : 'deep_no_desc')
                  .replaceAll('{make}', _make),
              style: AppTextStyles.caption,
            ),
          if (ftb != null)
            Text(
              ftb,
              style: AppTextStyles.caption.copyWith(color: KitTone.warn.color),
            ),
          SizedBox(height: 4.h),
          Wrap(
            spacing: 6.w,
            runSpacing: 4.h,
            children: [
              if (f.activeNow)
                KitChip(context.tr('deep_active_now'), tone: KitTone.crit),
              if (f.lampOn)
                KitChip(context.tr('deep_lamp_on'), tone: KitTone.crit),
              if (f.confirmed && !f.activeNow)
                KitChip(context.tr('deep_stored'), tone: KitTone.warn),
              if (f.pending && !f.confirmed)
                KitChip(context.tr('deep_pending'), tone: KitTone.warn),
            ],
          ),
          for (final key in [
            if (f.activeNow) 'deep_st_active',
            if (f.confirmed && !f.activeNow) 'deep_st_stored',
            if (f.pending && !f.confirmed && !f.activeNow) 'deep_st_pending',
            if (f.lampOn) 'deep_st_lamp',
          ])
            Padding(
              padding: EdgeInsets.only(top: 4.h),
              child: Text('• ${context.tr(key)}', style: AppTextStyles.caption),
            ),
          SizedBox(height: 6.h),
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
    );
  }

  // ── What it watches ─────────────────────────────────────────────────────

  Widget _monitored(ModuleReport r) {
    final parts = r.components;
    return _section(context.tr('deep_monitored'), [
      if (r.monitored == null)
        Text(
          context.tr('deep_monitored_unsupported'),
          style: AppTextStyles.caption,
        )
      else ...[
        Text(context.tr('deep_monitored_hint'), style: AppTextStyles.caption),
        SizedBox(height: 6.h),
        Text(
          context
              .tr('deep_monitored_count')
              .replaceAll('{n}', '${parts.length}'),
          style: AppTextStyles.caption,
        ),
        SizedBox(height: 6.h),
        for (final e in parts.entries) _partRow(e.key, e.value),
      ],
    ]);
  }

  Widget _partRow(String code, List<DtcRecord> records) {
    final failing = records.where((r) => r.faulty).toList();
    final untested =
        failing.isEmpty && records.every((r) => r.notTestedSinceClear);
    final (icon, tone) = failing.isNotEmpty
        ? (Icons.cancel_rounded, KitTone.crit)
        : untested
        ? (Icons.hourglass_empty_rounded, KitTone.neutral)
        : (Icons.check_circle_rounded, KitTone.ok);
    final lang = Localizations.localeOf(context).languageCode;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 4.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: tone.color, size: 18.r),
          SizedBox(width: 8.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_descriptions[code] ?? code, style: AppTextStyles.label),
                Text(
                  [
                    code,
                    if (untested) context.tr('deep_not_tested'),
                    for (final f in failing)
                      ?failureTypeText(f.failureType, lang),
                  ].join(' · '),
                  style: AppTextStyles.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Snapshots ───────────────────────────────────────────────────────────

  Widget _snapshots(ModuleReport r) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        context.tr('deep_snapshots'),
        style: AppTextStyles.label.copyWith(fontWeight: FontWeight.w700),
      ),
      Text(context.tr('deep_snapshots_hint'), style: AppTextStyles.caption),
      SizedBox(height: 6.h),
      for (final e in r.snapshots.entries)
        SelectableText(
          '${e.key}: ${e.value}',
          textDirection: TextDirection.ltr,
          style: AppTextStyles.caption.copyWith(
            fontFamily: 'monospace',
            color: AppColors.accentCyan,
          ),
        ),
    ],
  );

  /// The car's maker, for "a BMW code"; "the maker" when unknown.
  String get _make =>
      AiVehicle.of(widget.vin).make ?? context.tr('deep_the_maker');

  Widget _section(String title, List<Widget> children) => KitCard(
    padding: EdgeInsets.all(14.r),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTextStyles.label.copyWith(fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 8.h),
        ...children,
      ],
    ),
  );
}

/// SAE J2012 failure types — the third byte of a UDS fault code — as a
/// driver would read them. Null for a type not listed or no byte at all.
String? failureTypeText(int? ftb, String languageCode) {
  if (ftb == null || ftb == 0) return null;
  final ar = languageCode == 'ar';
  return switch (ftb) {
    0x01 => ar ? 'عطل كهربائي عام' : 'General electrical failure',
    0x11 => ar ? 'تماس مع الأرضي' : 'Short to ground',
    0x12 => ar ? 'تماس مع البطارية' : 'Short to battery',
    0x13 => ar ? 'دائرة مفتوحة (مفصولة)' : 'Circuit open',
    0x14 => ar ? 'تماس مع الأرضي أو دائرة مفتوحة' : 'Short to ground or open',
    0x15 =>
      ar ? 'تماس مع البطارية أو دائرة مفتوحة' : 'Short to battery or open',
    0x16 => ar ? 'الجهد أقل من الحد' : 'Voltage below threshold',
    0x17 => ar ? 'الجهد أعلى من الحد' : 'Voltage above threshold',
    0x18 => ar ? 'التيار أقل من الحد' : 'Current below threshold',
    0x19 => ar ? 'التيار أعلى من الحد' : 'Current above threshold',
    0x1A => ar ? 'المقاومة أقل من الحد' : 'Resistance below threshold',
    0x1B => ar ? 'المقاومة أعلى من الحد' : 'Resistance above threshold',
    0x1C => ar ? 'الجهد خارج النطاق' : 'Voltage out of range',
    0x1D => ar ? 'التيار خارج النطاق' : 'Current out of range',
    0x1E => ar ? 'المقاومة خارج النطاق' : 'Resistance out of range',
    0x1F => ar ? 'خلل متقطع في الدائرة' : 'Circuit intermittent',
    0x29 => ar ? 'إشارة غير صالحة' : 'Signal invalid',
    0x49 => ar ? 'عطل إلكتروني داخلي' : 'Internal electronic failure',
    0x4B => ar ? 'حرارة زائدة' : 'Over temperature',
    0x54 => ar ? 'المعايرة مفقودة' : 'Missing calibration',
    0x55 => ar ? 'غير مُهيّأ' : 'Not configured',
    0x56 => ar ? 'تهيئة غير صحيحة' : 'Invalid configuration',
    _ => null,
  };
}
