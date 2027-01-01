import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/services/dtc_repository.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/ui_kit/ui_kit.dart';
import 'diagnosticCodesScreen/open_code_detail.dart';

class DtcLookupPage extends StatefulWidget {
  const DtcLookupPage({super.key});

  @override
  State<DtcLookupPage> createState() => _DtcLookupPageState();
}

class _DtcLookupPageState extends State<DtcLookupPage> {
  final _controller = TextEditingController();
  final _repository = DtcRepository();

  String? _result;

  /// The code [_result] describes.
  String? _resultCode;
  String? _error;
  bool _isLoading = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final code = _controller.text.trim();
    if (code.isEmpty) {
      setState(() {
        _error = context.tr('dtc_enter_code_error');
        _result = null;
      });
      return;
    }

    // Pre-translate error messages before async gap
    final noDescMsg = '${context.tr('dtc_no_description_prefix')} "$code".';
    final fetchFailedMsg = context.tr('dtc_fetch_failed');

    setState(() {
      _isLoading = true;
      _error = null;
      _result = null;
    });

    try {
      final languageCode = Localizations.localeOf(context).languageCode;
      final description = await _repository.getDtcDescription(
        code,
        languageCode: languageCode,
      );
      if (!mounted) return;
      setState(() {
        if (description == null || description.isEmpty) {
          _result = null;
          _error = noDescMsg;
        } else {
          _result = description;
          _resultCode = code;
          _error = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _result = null;
        _error = fetchFailedMsg;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: KitBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  canPop ? 12.w : 20.w,
                  8.h,
                  20.w,
                  12.h,
                ),
                child: Row(
                  children: [
                    if (canPop) ...[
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
                    ],
                    Expanded(
                      child: KitHeader(
                        context.tr('dtc_lookup_title'),
                        subtitle: context.tr('dtc_lookup_sub'),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20.w, 4.h, 20.w, 24.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      KitCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildField(),
                            SizedBox(height: 12.h),
                            KitButton(
                              label: context.tr('dtc_get_description'),
                              icon: Icons.search_rounded,
                              isLoading: _isLoading,
                              onPressed: _isLoading ? null : _lookup,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: 16.h),
                      if (_result != null)
                        _buildResult(_result!)
                      else if (_error != null)
                        _buildError(_error!),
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

  Widget _buildField() {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14.r),
      borderSide: BorderSide(color: color),
    );
    return TextField(
      controller: _controller,
      textInputAction: TextInputAction.search,
      textCapitalization: TextCapitalization.characters,
      autocorrect: false,
      // Codes are Latin letters + digits: keep them left-to-right in Arabic.
      textDirection: TextDirection.ltr,
      style: AppTextStyles.title.copyWith(fontWeight: FontWeight.w700),
      cursorColor: AppColors.accentCyan,
      decoration: InputDecoration(
        labelText: context.tr('dtc_enter_code_hint'),
        labelStyle: AppTextStyles.label.copyWith(
          color: AppColors.textSecondary,
        ),
        floatingLabelStyle: AppTextStyles.label.copyWith(
          color: AppColors.accentCyan,
        ),
        prefixIcon: Icon(
          Icons.tag_rounded,
          color: AppColors.textSecondary,
          size: 20.r,
        ),
        filled: true,
        fillColor: const Color(0x0AFFFFFF), // white 4%
        border: border(KitColors.line),
        enabledBorder: border(KitColors.line),
        focusedBorder: border(AppColors.accentCyan),
      ),
      onSubmitted: (_) => _lookup(),
    );
  }

  Widget _buildResult(String description) {
    return KitCard(
      accent: AppColors.accentCyan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const KitIconBadge(Icons.description_outlined, size: 36),
              SizedBox(width: 10.w),
              Expanded(child: KitCaption(context.tr('dtc_description_label'))),
            ],
          ),
          SizedBox(height: 10.h),
          Text(description, style: AppTextStyles.body),
          if (_resultCode != null && hasCodeDetail(_resultCode!)) ...[
            SizedBox(height: 14.h),
            KitButton(
              key: const Key('dtc_lookup_explain'),
              label: context.tr('dtc_guide_open'),
              icon: Icons.image_search_outlined,
              onPressed: () => openCodeDetail(
                context,
                code: _resultCode!,
                description: description,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildError(String message) {
    return KitCard(
      accent: KitTone.crit.solid,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const KitIconBadge(
            Icons.error_outline_rounded,
            tone: KitTone.crit,
            size: 36,
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 6.h),
              child: Text(
                message,
                style: AppTextStyles.label.copyWith(color: KitTone.crit.color),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
