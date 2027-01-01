import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/dtc_history_service.dart';
import '../../../../../core/services/dtc_repository.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import '../diagnosticCodesScreen/open_code_detail.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _filter = 'All';
  bool   _loading = true;

  static const _filters = ['All', 'With Codes', 'Clean'];

  @override
  void initState() {
    super.initState();
    DtcHistoryService.instance.load().then((_) {
      if (mounted) setState(() => _loading = false);
    });
  }

  List<DtcHistoryEntry> get _filtered {
    final all = DtcHistoryService.instance.entries;
    switch (_filter) {
      case 'With Codes': return all.where((e) => e.hasCodes).toList();
      case 'Clean':      return all.where((e) => !e.hasCodes).toList();
      default:           return all;
    }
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
              if (_loading)
                const Expanded(child: Center(
                  child: CircularProgressIndicator(color: AppColors.accentCyan)))
              else ...[
                _buildStats(),
                _buildFilterRow(),
                Expanded(child: _buildList()),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────

  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(4.w, 8.h, 4.w, 8.h),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back, color: AppColors.accentCyan),
            tooltip: context.tr('back'),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(child: KitHeader(context.tr('history_title'))),
          if (DtcHistoryService.instance.entries.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_outline,
                  color: AppColors.accentOrange),
              tooltip: context.tr('clear_all'),
              onPressed: _confirmClear,
            ),
        ],
      ),
    );
  }

  // ── Stats ─────────────────────────────────────────────────────────────────

  Widget _buildStats() {
    final all      = DtcHistoryService.instance.entries;
    final withCode = all.where((e) => e.hasCodes).length;
    final clean    = all.where((e) => !e.hasCodes).length;

    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 4.h),
      child: Row(
        children: [
          Expanded(child: KitMetric(compact: true,
              label: context.tr('total_scans'), value: '${all.length}',
              valueColor: AppColors.accentCyan)),
          SizedBox(width: 8.w),
          Expanded(child: KitMetric(compact: true,
              label: context.tr('with_codes'), value: '$withCode',
              valueColor: withCode > 0
                  ? AppColors.accentOrange : AppColors.textLight)),
          SizedBox(width: 8.w),
          Expanded(child: KitMetric(compact: true,
              label: context.tr('clean_scan'), value: '$clean',
              valueColor: AppColors.statusOk)),
        ],
      ),
    );
  }

  // ── Filters ───────────────────────────────────────────────────────────────

  Widget _buildFilterRow() {
    return SizedBox(
      height: 48.h,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 16.w),
        children: _filters.map((f) {
          final sel = f == _filter;
          return Padding(
            padding: EdgeInsetsDirectional.only(end: 6.w),
            child: Semantics(
              button: true,
              selected: sel,
              child: InkWell(
                onTap: () => setState(() => _filter = f),
                borderRadius: BorderRadius.circular(999),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: EdgeInsets.symmetric(
                        horizontal: 14.w, vertical: 7.h),
                    decoration: BoxDecoration(
                      color: sel ? KitTone.cyan.soft : KitTone.neutral.soft,
                      border: Border.all(
                        color: sel
                            ? AppColors.accentCyan.withValues(alpha: 0.45)
                            : AppColors.transparent,
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(_trFilter(f),
                        style: AppTextStyles.label.copyWith(
                          fontWeight: FontWeight.w600,
                          color: sel
                              ? AppColors.accentCyan
                              : AppColors.textSecondary,
                        )),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // ── List ──────────────────────────────────────────────────────────────────

  Widget _buildList() {
    final items = _filtered;
    if (items.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: 32.w, vertical: 16.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const KitIconBadge(Icons.history, size: 64),
              SizedBox(height: 16.h),
              Text(context.tr('no_scan_history_yet'),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.title),
              SizedBox(height: 6.h),
              Text(context.tr('run_scan_to_log'),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.label.copyWith(
                      fontWeight: FontWeight.w400,
                      color: AppColors.textSecondary)),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(16.w, 6.h, 16.w, 20.h),
      itemCount: items.length,
      separatorBuilder: (_, _) => SizedBox(height: 10.h),
      itemBuilder: (_, i) => _buildEntry(items[i], i),
    );
  }

  // ── Single history entry ──────────────────────────────────────────────────

  Widget _buildEntry(DtcHistoryEntry entry, int index) {
    final hasCode   = entry.hasCodes;
    final confirmed = entry.confirmedCount;
    final pending   = entry.pendingCount;
    // Slide in from the reading-start side.
    final dir = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;

    // Strip '~' from pending codes for display
    final displayCodes = entry.codes
        .map((c) => c.startsWith('~') ? c.substring(1) : c)
        .toSet()
        .toList();

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 250 + index * 60),
      builder: (_, v, child) => Opacity(
          opacity: v,
          child: Transform.translate(
              offset: Offset(dir * 30 * (1 - v), 0), child: child)),
      child: KitCard(
        padding: EdgeInsets.all(14.r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Row 1: icon + date + mileage + badge ──────────────────────
            Row(
              children: [
                KitIconBadge(
                  hasCode
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  tone: hasCode ? KitTone.orange : KitTone.ok,
                  size: 38,
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _formatDate(entry.scannedAt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.label.copyWith(
                            fontWeight: FontWeight.w700),
                      ),
                      SizedBox(height: 2.h),
                      Text(
                        '${_fmtKm(entry.mileageKm)} ${context.tr('unit_km')}',
                        style: AppTextStyles.caption,
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                KitChip(
                  hasCode
                      ? (entry.codes.length == 1
                          ? context.tr('history_code_one')
                          : context.tr('history_codes_n')
                              .replaceAll('{n}', '${entry.codes.length}'))
                      : context.tr('clean_scan'),
                  tone: hasCode ? KitTone.orange : KitTone.ok,
                ),
              ],
            ),
            // ── Row 2: confirmed/pending breakdown ────────────────────────
            if (hasCode && (confirmed > 0 || pending > 0)) ...[
              SizedBox(height: 10.h),
              Wrap(
                spacing: 6.w, runSpacing: 6.h,
                children: [
                  if (confirmed > 0)
                    KitChip(context.tr('history_confirmed_n')
                        .replaceAll('{n}', '$confirmed'), tone: KitTone.crit),
                  if (pending > 0)
                    KitChip(context.tr('history_pending_n')
                        .replaceAll('{n}', '$pending'), tone: KitTone.warn),
                ],
              ),
            ],
            // ── Row 3: code chips ─────────────────────────────────────────
            if (displayCodes.isNotEmpty) ...[
              SizedBox(height: 10.h),
              Wrap(
                spacing: 6.w, runSpacing: 6.h,
                children: displayCodes.map(_codeChip).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// One stored code. A well-formed trouble code opens its illustrated
  /// explanation.
  Widget _codeChip(String c) {
    final label = Text(c,
        textDirection: TextDirection.ltr,
        style: AppTextStyles.label.copyWith(
            fontSize: 12.sp, fontWeight: FontWeight.w700,
            color: AppColors.accentCyan));
    final padding = EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h);
    final radius = BorderRadius.circular(8.r);
    if (!hasCodeDetail(c)) {
      return Container(
        padding: padding,
        decoration: BoxDecoration(color: KitColors.raised, borderRadius: radius),
        child: label,
      );
    }
    return Material(
      color: KitColors.raised,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('history_code_$c'),
        onTap: () => _openCode(c),
        child: Padding(
          padding: padding,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              label,
              SizedBox(width: 4.w),
              Icon(Icons.chevron_right_rounded,
                  size: 14.r, color: AppColors.accentCyan),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openCode(String code) async {
    final lang = Localizations.localeOf(context).languageCode;
    String? description;
    try {
      description =
          await DtcRepository().getDtcDescription(code, languageCode: lang);
    } catch (_) {
      // No description: the details screen still explains the code.
    }
    if (!mounted) return;
    await openCodeDetail(context, code: code, description: description);
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  String _trFilter(String f) {
    switch (f) {
      case 'All':        return context.tr('all');
      case 'With Codes': return context.tr('with_codes');
      case 'Clean':      return context.tr('clean_scan');
      default:           return f;
    }
  }

  /// 42500 → "42,500".
  static String _fmtKm(double km) {
    final s = km.toStringAsFixed(0);
    final neg = s.startsWith('-');
    final digits = neg ? s.substring(1) : s;
    final b = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) b.write(',');
      b.write(digits[i]);
    }
    return neg ? '-$b' : b.toString();
  }

  String _formatDate(DateTime d) {
    final now = DateTime.now();
    final diff = now.difference(d);
    if (diff.inDays == 0) {
      return '${context.tr('history_today')}  ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';
    } else if (diff.inDays == 1) {
      return '${context.tr('history_yesterday')}  ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';
    }
    // Left-to-right isolate: keeps "2026-08-02" from being reordered in
    // Arabic.
    return '\u2066${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}  '
        '${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}\u2069';
  }

  void _confirmClear() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: KitColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.r),
          side: const BorderSide(color: KitColors.line),
        ),
        title: Text(context.tr('clear_history'), style: AppTextStyles.title),
        content: Text(
          context.tr('clear_history_content'),
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('cancel'),
                style: const TextStyle(color: AppColors.accentCyan)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              await DtcHistoryService.instance.clearHistory();
              if (mounted) setState(() {});
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accentOrange,
              foregroundColor: AppColors.onAccent,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12.r)),
            ),
            child: Text(context.tr('clear_all')),
          ),
        ],
      ),
    );
  }
}
