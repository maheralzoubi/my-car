import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/ui_kit/ui_kit.dart';
import '../bloc/roadside_bloc.dart';
import '../bloc/roadside_event.dart';
import '../bloc/roadside_state.dart';
import '../widgets/roadside_ui.dart';
import 'roadside_error_snackbar.dart';

class RatingScreen extends StatefulWidget {
  const RatingScreen({super.key});

  @override
  State<RatingScreen> createState() => _RatingScreenState();
}

class _RatingScreenState extends State<RatingScreen>
    with SingleTickerProviderStateMixin {
  int _stars = 0;
  bool _submitting = false;
  final _reviewCtrl = TextEditingController();
  late final AnimationController _checkCtrl;
  late final Animation<double> _checkScale;

  @override
  void initState() {
    super.initState();
    _checkCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _checkScale = CurvedAnimation(parent: _checkCtrl, curve: Curves.elasticOut);
    _checkCtrl.forward();
  }

  @override
  void dispose() {
    _reviewCtrl.dispose();
    _checkCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    // The listener resets and leaves once the rating is saved (phase done),
    // so a failed rating keeps the user here with an error.
    setState(() => _submitting = true);
    context.read<RoadsideBloc>().add(
      SubmitRating(
        _stars == 0 ? 5 : _stars,
        _reviewCtrl.text.isEmpty ? null : _reviewCtrl.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<RoadsideBloc, RoadsideState>(
      listener: (context, state) {
        if (state.phase == RoadsidePhase.done) {
          context.read<RoadsideBloc>().add(const ResetFlow());
          Navigator.of(context).popUntil((r) => r.isFirst);
        } else if (state.error != null) {
          setState(() => _submitting = false);
          showRoadsideError(context, state.error!);
        }
      },
      builder: (context, state) {
        final driver = state.activeRequest?.assignedDriver;
        final service = state.selectedService;
        // What the driver collected: the same amount (and format) as the
        // estimate total, the tracking cash chip and history.
        final price = state.activeRequest?.displayPrice ?? 0;
        final cashCollected = state.activeRequest?.cashCollected ?? false;
        final serviceName = service?.localizedLabel(context);

        return Scaffold(
          backgroundColor: KitColors.screen,
          body: KitBackground(
            navy: true,
            child: SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(16.w, 24.h, 16.w, 16.h),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Success check
                          Center(
                            child: ScaleTransition(
                              scale: _checkScale,
                              child: Container(
                                width: 88.r,
                                height: 88.r,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: KitTone.ok.soft,
                                  border: Border.all(
                                    color: AppColors.statusOk.withValues(
                                      alpha: 0.45,
                                    ),
                                    width: 2,
                                  ),
                                ),
                                child: Icon(
                                  Icons.check_rounded,
                                  color: AppColors.statusOk,
                                  size: 44.r,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 16.h),
                          Semantics(
                            header: true,
                            child: Text(
                              context.tr('rs_service_completed'),
                              textAlign: TextAlign.center,
                              style: AppTextStyles.headline.copyWith(
                                fontSize: 22.sp,
                              ),
                            ),
                          ),
                          SizedBox(height: 6.h),
                          Text(
                            serviceName == null
                                ? context.tr('rs_completed_body_generic')
                                : trArgs(context, 'rs_completed_body', {
                                    'service': serviceName,
                                  }),
                            textAlign: TextAlign.center,
                            style: AppTextStyles.label.copyWith(
                              fontWeight: FontWeight.w400,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          SizedBox(height: 20.h),

                          // Receipt card
                          KitCard(
                            child: Column(
                              children: [
                                _ReceiptRow(
                                  label: context.tr('rs_receipt_service'),
                                  value: Text(
                                    serviceName ?? '—',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: _valueStyle(),
                                  ),
                                ),
                                SizedBox(height: 10.h),
                                _ReceiptRow(
                                  label: context.tr('rs_receipt_amount'),
                                  value: Text(
                                    roadsideMoney(price),
                                    textDirection: TextDirection.ltr,
                                    style: AppTextStyles.headline.copyWith(
                                      fontSize: 18.sp,
                                      color: AppColors.accentOrange,
                                    ),
                                  ),
                                ),
                                SizedBox(height: 10.h),
                                _ReceiptRow(
                                  label: context.tr('rs_receipt_payment'),
                                  value: Text(
                                    context.tr('rs_cash'),
                                    style: _valueStyle(),
                                  ),
                                ),
                                SizedBox(height: 10.h),
                                _ReceiptRow(
                                  label: context.tr('rs_receipt_status'),
                                  value: cashCollected
                                      ? KitChip(
                                          context.tr('rs_paid'),
                                          tone: KitTone.ok,
                                          icon: Icons.check_rounded,
                                        )
                                      : KitChip(
                                          context.tr('rs_pending'),
                                          tone: KitTone.warn,
                                          icon: Icons.schedule_rounded,
                                        ),
                                ),
                              ],
                            ),
                          ),

                          SizedBox(height: 12.h),

                          // Driver rating
                          if (driver != null)
                            KitCard(
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      RoadsideAvatar(
                                        driver.avatarInitials,
                                        size: 46,
                                      ),
                                      SizedBox(width: 12.w),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              driver.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: _valueStyle().copyWith(
                                                fontSize: 15.sp,
                                              ),
                                            ),
                                            Text(
                                              driver.vehicleType,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTextStyles.caption
                                                  .copyWith(fontSize: 12.sp),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 16.h),
                                  Text(
                                    context.tr('how_was_experience'),
                                    textAlign: TextAlign.center,
                                    style: AppTextStyles.label.copyWith(
                                      fontSize: 14.sp,
                                    ),
                                  ),
                                  SizedBox(height: 6.h),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: List.generate(
                                      5,
                                      (i) => _StarButton(
                                        filled: i < _stars,
                                        label: trArgs(context, 'rs_star_n', {
                                          'n': i + 1,
                                        }),
                                        onTap: () =>
                                            setState(() => _stars = i + 1),
                                      ),
                                    ),
                                  ),
                                  if (_stars > 0) ...[
                                    SizedBox(height: 2.h),
                                    Text(
                                      context.tr('rs_stars_$_stars'),
                                      style: AppTextStyles.label.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.statusWarning,
                                      ),
                                    ),
                                  ],
                                  SizedBox(height: 12.h),
                                  TextField(
                                    controller: _reviewCtrl,
                                    maxLines: 2,
                                    cursorColor: AppColors.accentOrange,
                                    style: AppTextStyles.label.copyWith(
                                      fontSize: 14.sp,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: context.tr('rs_review_hint'),
                                      hintStyle: AppTextStyles.label.copyWith(
                                        fontWeight: FontWeight.w400,
                                        color: AppColors.textMuted,
                                      ),
                                      filled: true,
                                      fillColor: KitColors.screen.withValues(
                                        alpha: 0.6,
                                      ),
                                      enabledBorder: _fieldBorder(
                                        KitColors.line,
                                      ),
                                      focusedBorder: _fieldBorder(
                                        AppColors.accentOrange.withValues(
                                          alpha: 0.6,
                                        ),
                                      ),
                                      border: _fieldBorder(KitColors.line),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 16.h),
                    child: KitButton(
                      label: context.tr(
                        _stars > 0 ? 'rs_submit_rating' : 'rs_skip_done',
                      ),
                      variant: KitButtonVariant.orange,
                      isLoading: _submitting,
                      onPressed: _submitting ? null : _submit,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  TextStyle _valueStyle() =>
      AppTextStyles.label.copyWith(fontWeight: FontWeight.w600);

  OutlineInputBorder _fieldBorder(Color c) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14.r),
    borderSide: BorderSide(color: c),
  );
}

/// One rating star with a 46px touch target.
class _StarButton extends StatelessWidget {
  const _StarButton({
    required this.filled,
    required this.label,
    required this.onTap,
  });

  final bool filled;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: filled,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24.r,
        child: SizedBox.square(
          dimension: 46.r,
          child: Icon(
            filled ? Icons.star_rounded : Icons.star_outline_rounded,
            color: filled ? AppColors.statusWarning : AppColors.textMuted,
            size: 36.r,
          ),
        ),
      ),
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  final String label;
  final Widget value;

  const _ReceiptRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.label.copyWith(
              fontWeight: FontWeight.w400,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        SizedBox(width: 12.w),
        Flexible(
          flex: 2,
          child: Align(alignment: AlignmentDirectional.centerEnd, child: value),
        ),
      ],
    );
  }
}
