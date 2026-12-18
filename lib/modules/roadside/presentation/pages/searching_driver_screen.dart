import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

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
import 'tracking_screen.dart';

class SearchingDriverScreen extends StatefulWidget {
  const SearchingDriverScreen({super.key});

  @override
  State<SearchingDriverScreen> createState() => _SearchingDriverScreenState();
}

class _SearchingDriverScreenState extends State<SearchingDriverScreen>
    with TickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  late final AnimationController _rotateCtrl;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
    _rotateCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
    // A submit that fails fast (offline, photo upload rejected) can finish
    // before this screen subscribes, so the listener never sees the
    // searching -> estimate transition. Leave the same way it would.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = context.read<RoadsideBloc>().state;
      if (state.phase == RoadsidePhase.estimate && state.error != null) {
        Navigator.of(context).pop();
      }
    });
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _rotateCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<RoadsideBloc, RoadsideState>(
      // Only a searching -> estimate transition (submit failed) means leave;
      // draft edits still in the queue when this screen opens don't.
      listenWhen: (prev, curr) =>
          curr.phase != RoadsidePhase.estimate ||
          prev.phase == RoadsidePhase.searching,
      listener: (context, state) {
        if (state.phase == RoadsidePhase.tracking) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const TrackingScreen()),
          );
        } else if (state.phase == RoadsidePhase.idle) {
          Navigator.of(context).popUntil((r) => r.isFirst);
        } else if (state.phase == RoadsidePhase.estimate) {
          // Submit failed; the estimate screen underneath shows the error.
          Navigator.of(context).pop();
        } else if (state.error != null) {
          // The backend refused to cancel; the request is still live.
          setState(() => _cancelling = false);
          showRoadsideError(context, state.error!);
        }
      },
      child: BlocBuilder<RoadsideBloc, RoadsideState>(
        builder: (context, state) {
          final service = state.selectedService;
          final center =
              state.customerLocation ?? const LatLng(24.7136, 46.6753);

          return Scaffold(
            backgroundColor: KitColors.screen,
            body: LayoutBuilder(
              builder: (context, constraints) {
                // The radar sits in the middle of the map area left above
                // the sheet; the map is padded so the user's spot is there.
                final mapBottom = constraints.maxHeight * 0.42;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: IgnorePointer(
                        child: GoogleMap(
                          initialCameraPosition: CameraPosition(
                            target: center,
                            zoom: 15,
                          ),
                          padding: EdgeInsets.only(bottom: mapBottom),
                          zoomControlsEnabled: false,
                          myLocationButtonEnabled: false,
                          mapToolbarEnabled: false,
                          style: roadsideDarkMapStyle,
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      bottom: mapBottom,
                      child: Center(
                        child: _Radar(pulse: _pulseCtrl, rotate: _rotateCtrl),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(12.w, 0, 12.w, 14.h),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _SearchCard(service: service),
                              SizedBox(height: 8.h),
                              KitButton(
                                label: context.tr('cancel'),
                                variant: KitButtonVariant.raised,
                                isLoading: _cancelling,
                                // Waits for the backend (the idle listener
                                // pops); also held until the request exists,
                                // so a cancel can't race the create call.
                                onPressed: _cancelling || state.isSubmitting
                                    ? null
                                    : () {
                                        setState(() => _cancelling = true);
                                        context.read<RoadsideBloc>().add(
                                          const CancelRequest(),
                                        );
                                      },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// Orange pulses and sweep around the user's cyan dot.
class _Radar extends StatelessWidget {
  const _Radar({required this.pulse, required this.rotate});

  final Animation<double> pulse;
  final Animation<double> rotate;

  @override
  Widget build(BuildContext context) {
    const color = AppColors.accentOrange;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 220.r,
        child: Stack(
          alignment: Alignment.center,
          children: [
            ...List.generate(3, (i) {
              return AnimatedBuilder(
                animation: pulse,
                builder: (_, _) {
                  final progress = (pulse.value + i / 3) % 1.0;
                  final size = 40.r + progress * 170.r;
                  return Opacity(
                    opacity: (1 - progress) * 0.5,
                    child: Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: color, width: 2),
                      ),
                    ),
                  );
                },
              );
            }),
            AnimatedBuilder(
              animation: rotate,
              builder: (_, _) => Transform.rotate(
                angle: rotate.value * 2 * pi,
                child: CustomPaint(
                  size: Size.square(190.r),
                  painter: const _RadarSweepPainter(color),
                ),
              ),
            ),
            // The user (cyan dot with a soft halo, as in the design).
            Container(
              width: 34.r,
              height: 34.r,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.accentCyan.withValues(alpha: 0.18),
              ),
              alignment: Alignment.center,
              child: Container(
                width: 15.r,
                height: 15.r,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.accentCyan,
                  border: Border.all(color: KitColors.screen, width: 2.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The sheet card: title + service chip, copy, the three metrics, a note.
class _SearchCard extends StatelessWidget {
  const _SearchCard({required this.service});

  final ServiceType? service;

  @override
  Widget build(BuildContext context) {
    final s = service;
    final min = context.tr('rs_unit_min');
    return KitCard(
      color: KitColors.card.withValues(alpha: 0.96),
      padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 14.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    context.tr('finding_nearest_driver'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.title.copyWith(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (s != null) ...[
                SizedBox(width: 8.w),
                Flexible(
                  child: KitChip(
                    s.localizedLabel(context),
                    tone: KitTone.orange,
                    icon: s.icon,
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: 4.h),
          Text(
            s == null
                ? context.tr('rs_looking_generic')
                : trArgs(context, 'rs_looking_for', {
                    'service': s.localizedLabel(context),
                  }),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
          ),
          SizedBox(height: 12.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: RoadsideInlineMetric(
                  label: context.tr('avg_arrival'),
                  value: '~${s?.etaMinutes ?? 15}',
                  unit: min,
                ),
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: RoadsideInlineMetric(
                  label: context.tr('search_radius_label'),
                  value: '< 5',
                  unit: context.tr('unit_km'),
                ),
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: RoadsideInlineMetric(
                  label: context.tr('drivers_online'),
                  value: '12',
                  valueColor: AppColors.statusOk,
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          const Divider(height: 1, color: KitColors.line),
          SizedBox(height: 10.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: AppColors.textSecondary,
                size: 16.r,
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: Text(
                  context.tr('rs_notify_note'),
                  style: AppTextStyles.caption.copyWith(fontSize: 11.5.sp),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RadarSweepPainter extends CustomPainter {
  final Color color;
  const _RadarSweepPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    final paint = Paint()
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          color.withValues(alpha: 0.0),
          color.withValues(alpha: 0.28),
          color.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.5, 0.9, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.fill;

    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(covariant _RadarSweepPainter old) => old.color != color;
}
