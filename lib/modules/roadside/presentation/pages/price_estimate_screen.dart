import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/ui_kit/ui_kit.dart';
import '../../data/models/service_type.dart';
import '../bloc/roadside_bloc.dart';
import '../bloc/roadside_event.dart';
import '../bloc/roadside_state.dart';
import '../widgets/roadside_ui.dart';
import 'roadside_error_snackbar.dart';
import 'searching_driver_screen.dart';

class PriceEstimateScreen extends StatefulWidget {
  const PriceEstimateScreen({super.key});

  @override
  State<PriceEstimateScreen> createState() => _PriceEstimateScreenState();
}

class _PriceEstimateScreenState extends State<PriceEstimateScreen> {
  final _notesCtrl = TextEditingController();
  final _picker = ImagePicker();

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _addPhoto() async {
    final xFile = await _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 70,
    );
    if (xFile != null && mounted) {
      context.read<RoadsideBloc>().add(AddPhotoPath(xFile.path));
    }
  }

  void _submit(RoadsideState state) {
    if (_notesCtrl.text.isNotEmpty) {
      context.read<RoadsideBloc>().add(UpdateNotes(_notesCtrl.text));
    }
    context.read<RoadsideBloc>().add(const SubmitRequest());
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const SearchingDriverScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<RoadsideBloc, RoadsideState>(
      listener: (context, state) {
        if (state.phase == RoadsidePhase.idle) {
          Navigator.of(context).popUntil((r) => r.isFirst);
        } else if (state.phase == RoadsidePhase.estimate &&
            state.error != null) {
          showRoadsideError(context, state.error!);
        }
      },
      child: BlocBuilder<RoadsideBloc, RoadsideState>(
        builder: (context, state) {
          // ResetFlow / CancelRequest clear the service while this screen is
          // still mounted under searching/tracking; the idle listener above
          // pops it, so draw nothing for that last frame instead of crashing.
          final service = state.selectedService;
          if (service == null) return const SizedBox.shrink();
          // The backend quote is the whole amount due (no fee on top): the
          // same number tracking, the receipt and history show afterwards.
          final breakdown = RoadsidePriceBreakdown.of(
            service,
            state.estimatedPrice ?? service.basePrice,
          );

          return Scaffold(
            backgroundColor: KitColors.screen,
            body: KitBackground(
              navy: true,
              child: SafeArea(
                child: Column(
                  children: [
                    RoadsideTopBar(title: context.tr('service_details')),
                    Expanded(
                      child: SingleChildScrollView(
                        // Bottom room so a floating error snackbar never covers the
                        // request button, even when scrolled to the end.
                        padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 96.h),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _ServiceSummaryCard(service: service),
                            SizedBox(height: 12.h),
                            _LocationCard(address: state.customerAddress),
                            SizedBox(height: 12.h),
                            _PriceBreakdownCard(breakdown: breakdown),
                            SizedBox(height: 12.h),
                            _NotesField(controller: _notesCtrl),
                            SizedBox(height: 16.h),
                            _PhotosSection(
                              paths: state.photoPaths,
                              // The bloc ignores photos past the limit.
                              onAdd:
                                  state.photoPaths.length <
                                      RoadsideState.maxPhotos
                                  ? _addPhoto
                                  : null,
                            ),
                            SizedBox(height: 24.h),
                            // In the scroll content (not pinned), so an error
                            // snackbar never covers it and blocks a retry.
                            KitButton(
                              label:
                                  '${context.tr('request_service_label')} — '
                                  '${roadsideMoney(breakdown.total, decimals: breakdown.decimals)}',
                              variant: KitButtonVariant.orange,
                              icon: Icons.local_shipping_rounded,
                              isLoading: state.isSubmitting,
                              onPressed: state.isSubmitting
                                  ? null
                                  : () => _submit(state),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ServiceSummaryCard extends StatelessWidget {
  final ServiceType service;

  const _ServiceSummaryCard({required this.service});

  @override
  Widget build(BuildContext context) {
    return KitCard(
      accent: AppColors.accentOrange,
      child: Row(
        children: [
          KitIconBadge(service.icon, tone: KitTone.orange, size: 48),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  service.localizedLabel(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.title.copyWith(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  service.localizedDescription(context),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                ),
              ],
            ),
          ),
          SizedBox(width: 8.w),
          KitChip(
            trArgs(context, 'rs_eta_approx', {'n': service.etaMinutes}),
            tone: KitTone.cyan,
            icon: Icons.schedule_rounded,
          ),
        ],
      ),
    );
  }
}

class _LocationCard extends StatelessWidget {
  final String address;
  const _LocationCard({required this.address});

  @override
  Widget build(BuildContext context) {
    return KitCard(
      child: Row(
        children: [
          const KitIconBadge(Icons.location_on_rounded, tone: KitTone.orange),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                KitCaption(context.tr('your_location')),
                SizedBox(height: 2.h),
                Text(
                  address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.label.copyWith(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PriceBreakdownCard extends StatelessWidget {
  final RoadsidePriceBreakdown breakdown;

  const _PriceBreakdownCard({required this.breakdown});

  @override
  Widget build(BuildContext context) {
    String money(double v) => roadsideMoney(v, decimals: breakdown.decimals);

    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KitCaption(context.tr('price_estimate_label')),
          SizedBox(height: 10.h),
          _PriceLine(
            label: context.tr('rs_base_fee'),
            value: money(breakdown.baseFee),
          ),
          SizedBox(height: 8.h),
          _PriceLine(
            label: context.tr('rs_distance_fee'),
            value: money(breakdown.distanceFee),
          ),
          Padding(
            padding: EdgeInsets.symmetric(vertical: 12.h),
            child: const Divider(height: 1, color: KitColors.line),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('total_estimate'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.label.copyWith(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                money(breakdown.total),
                textDirection: TextDirection.ltr,
                style: AppTextStyles.headline.copyWith(
                  fontSize: 24.sp,
                  color: AppColors.accentOrange,
                ),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          KitChip(
            context.tr('cash_payment'),
            tone: KitTone.ok,
            icon: Icons.payments_outlined,
          ),
        ],
      ),
    );
  }
}

class _PriceLine extends StatelessWidget {
  final String label;
  final String value;
  const _PriceLine({required this.label, required this.value});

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
        Text(
          value,
          textDirection: TextDirection.ltr,
          style: AppTextStyles.label.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _NotesField extends StatelessWidget {
  final TextEditingController controller;
  const _NotesField({required this.controller});

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(20.r),
      borderSide: BorderSide(color: c),
    );
    return TextField(
      controller: controller,
      maxLines: 3,
      minLines: 2,
      cursorColor: AppColors.accentOrange,
      style: AppTextStyles.label.copyWith(fontSize: 14.sp),
      decoration: InputDecoration(
        hintText: context.tr('rs_notes_hint'),
        hintStyle: AppTextStyles.label.copyWith(
          fontWeight: FontWeight.w400,
          color: AppColors.textMuted,
        ),
        prefixIcon: Icon(
          Icons.notes_rounded,
          color: AppColors.textSecondary,
          size: 20.r,
        ),
        filled: true,
        fillColor: KitColors.card,
        enabledBorder: border(KitColors.line),
        focusedBorder: border(AppColors.accentOrange.withValues(alpha: 0.6)),
        border: border(KitColors.line),
      ),
    );
  }
}

class _PhotosSection extends StatelessWidget {
  final List<String> paths;
  final VoidCallback? onAdd;

  const _PhotosSection({required this.paths, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                context.tr('photos'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.label.copyWith(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            SizedBox(width: 8.w),
            KitChip(
              trArgs(context, 'rs_photos_count', {
                'n': paths.length,
                'max': RoadsideState.maxPhotos,
              }),
            ),
            const Spacer(),
            if (onAdd != null)
              TextButton.icon(
                onPressed: onAdd,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.accentOrange,
                  minimumSize: Size(44.r, 44.r),
                ),
                icon: Icon(Icons.add_a_photo_rounded, size: 18.r),
                label: Text(
                  context.tr('add'),
                  style: AppTextStyles.label.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.accentOrange,
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: 6.h),
        if (paths.isNotEmpty)
          SizedBox(
            height: 80.r,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: paths.length,
              separatorBuilder: (_, _) => SizedBox(width: 8.w),
              itemBuilder: (_, i) => ClipRRect(
                borderRadius: BorderRadius.circular(14.r),
                // Camera captures are files on the device, not bundled assets.
                child: Image.file(
                  File(paths[i]),
                  width: 80.r,
                  height: 80.r,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    width: 80.r,
                    height: 80.r,
                    color: KitColors.card,
                    child: Icon(
                      Icons.image_outlined,
                      color: AppColors.textSecondary,
                      size: 24.r,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (paths.isEmpty)
          KitCard(
            padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
            child: Row(
              children: [
                Icon(
                  Icons.photo_camera_outlined,
                  color: AppColors.textMuted,
                  size: 20.r,
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Text(
                    context.tr('no_photos_added'),
                    style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
