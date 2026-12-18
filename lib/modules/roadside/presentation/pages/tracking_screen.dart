import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/ui_kit/ui_kit.dart';
import '../../../../core/utils/map_marker_helper.dart';
import '../../data/models/driver_model.dart';
import '../../data/models/service_request.dart';
import '../../data/models/service_type.dart';
import '../bloc/roadside_bloc.dart';
import '../bloc/roadside_event.dart';
import '../bloc/roadside_state.dart';
import '../widgets/roadside_ui.dart';
import 'rating_screen.dart';
import 'roadside_error_snackbar.dart';

class TrackingScreen extends StatefulWidget {
  const TrackingScreen({super.key});

  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen> {
  final Completer<GoogleMapController> _mapCtrl = Completer();
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  bool _cancelling = false;

  BitmapDescriptor? _customerPin;
  BitmapDescriptor? _driverPin;

  @override
  void initState() {
    super.initState();
    _preloadMarkers();
  }

  Future<void> _preloadMarkers() async {
    final customer = await MapMarkerHelper.buildPin(
      color: AppColors.accentCyan,
      icon: Icons.person_pin_circle_rounded,
    );
    final driver = await MapMarkerHelper.buildPin(
      color: AppColors.accentOrange,
      icon: Icons.local_shipping_rounded,
    );
    if (mounted) {
      setState(() {
        _customerPin = customer;
        _driverPin = driver;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<RoadsideBloc, RoadsideState>(
      listener: (context, state) async {
        if (state.phase == RoadsidePhase.rating) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const RatingScreen()),
          );
          return;
        }
        if (state.phase == RoadsidePhase.idle) {
          Navigator.of(context).popUntil((r) => r.isFirst);
          return;
        }
        if (state.error != null) {
          if (_cancelling) setState(() => _cancelling = false);
          showRoadsideError(context, state.error!);
        }
        if (state.activeRequest != null) {
          await _updateMap(state.activeRequest!);
        }
      },
      builder: (context, state) {
        final req = state.activeRequest;
        final driver = req?.assignedDriver;

        return Scaffold(
          backgroundColor: KitColors.screen,
          body: Stack(
            children: [
              // Map
              GoogleMap(
                initialCameraPosition: CameraPosition(
                  target:
                      req?.customerLocation ?? const LatLng(24.7136, 46.6753),
                  zoom: 14,
                ),
                onMapCreated: (ctrl) {
                  _mapCtrl.complete(ctrl);
                  if (req != null) _updateMap(req);
                },
                markers: _markers,
                polylines: _polylines,
                zoomControlsEnabled: false,
                myLocationButtonEnabled: false,
                mapToolbarEnabled: false,
                style: roadsideDarkMapStyle,
              ),

              // Status banner
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.all(12.r),
                    child: _StatusBanner(
                      request: req,
                      cancelling: _cancelling,
                      onCancel:
                          req?.status == RequestStatus.driverEnRoute &&
                              !_cancelling
                          ? () {
                              // The idle listener pops once the backend
                              // confirms; a refusal shows an error instead.
                              setState(() => _cancelling = true);
                              context.read<RoadsideBloc>().add(
                                const CancelRequest(),
                              );
                            }
                          : null,
                    ),
                  ),
                ),
              ),

              // Bottom driver card
              if (driver != null)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: _DriverCard(
                    driver: driver,
                    request: req!,
                    etaMinutes: _etaMinutesFor(req),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _updateMap(ServiceRequest req) async {
    final customer = req.customerLocation;
    final driverPos = req.driverLocation ?? customer;
    final youLabel = context.tr('your_location');
    final driverLabel = req.assignedDriver?.name ?? context.tr('rs_driver');

    final markers = <Marker>{
      Marker(
        markerId: const MarkerId('customer'),
        position: customer,
        icon:
            _customerPin ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        infoWindow: InfoWindow(title: youLabel),
      ),
      Marker(
        markerId: const MarkerId('driver'),
        position: driverPos,
        icon:
            _driverPin ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        infoWindow: InfoWindow(title: driverLabel),
      ),
    };

    // Dotted orange route, as in the design's map.
    final polylines = <Polyline>{
      Polyline(
        polylineId: const PolylineId('route'),
        points: [driverPos, customer],
        color: AppColors.accentOrange,
        width: 4,
        patterns: [PatternItem.dot, PatternItem.gap(12)],
      ),
    };

    setState(() {
      _markers = markers;
      _polylines = polylines;
    });

    if (_mapCtrl.isCompleted) {
      final ctrl = await _mapCtrl.future;
      final bounds = LatLngBounds(
        southwest: LatLng(
          min(driverPos.latitude, customer.latitude) - 0.005,
          min(driverPos.longitude, customer.longitude) - 0.005,
        ),
        northeast: LatLng(
          max(driverPos.latitude, customer.latitude) + 0.005,
          max(driverPos.longitude, customer.longitude) + 0.005,
        ),
      );
      ctrl.animateCamera(CameraUpdate.newLatLngBounds(bounds, 60));
    }
  }

  // Derived from the request on every build, so the card is right from the
  // first frame instead of "0 min" until the next update arrives.
  int _etaMinutesFor(ServiceRequest req) {
    final customer = req.customerLocation;
    final driverPos = req.driverLocation ?? customer;
    final dist = _haversine(
      driverPos.latitude,
      driverPos.longitude,
      customer.latitude,
      customer.longitude,
    );
    return max(1, (dist / 0.5).ceil());
  }

  double _haversine(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * pi / 180;
    final dLng = (lng2 - lng1) * pi / 180;
    final a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * pi / 180) *
            cos(lat2 * pi / 180) *
            sin(dLng / 2) *
            sin(dLng / 2);
    return r * 2 * atan2(sqrt(a), sqrt(1 - a));
  }
}

class _StatusBanner extends StatelessWidget {
  final ServiceRequest? request;
  final VoidCallback? onCancel;
  final bool cancelling;

  const _StatusBanner({
    required this.request,
    this.onCancel,
    this.cancelling = false,
  });

  String get _statusKey => switch (request?.status) {
    RequestStatus.driverFound => 'rs_status_driver_found',
    RequestStatus.driverEnRoute => 'rs_status_en_route',
    RequestStatus.arrived => 'rs_status_arrived',
    RequestStatus.inProgress => 'rs_status_in_progress',
    RequestStatus.completed => 'rs_status_completed',
    _ => 'rs_status_connecting',
  };

  IconData get _statusIcon => switch (request?.status) {
    RequestStatus.driverFound => Icons.check_circle_rounded,
    RequestStatus.driverEnRoute => Icons.navigation_rounded,
    RequestStatus.arrived => Icons.pin_drop_rounded,
    RequestStatus.inProgress => Icons.build_circle_rounded,
    RequestStatus.completed => Icons.task_alt_rounded,
    _ => Icons.search_rounded,
  };

  KitTone get _tone => switch (request?.status) {
    RequestStatus.driverFound => KitTone.ok,
    RequestStatus.driverEnRoute => KitTone.orange,
    RequestStatus.arrived => KitTone.ok,
    RequestStatus.inProgress => KitTone.cyan,
    RequestStatus.completed => KitTone.ok,
    _ => KitTone.neutral,
  };

  @override
  Widget build(BuildContext context) {
    return KitCard(
      color: KitColors.card.withValues(alpha: 0.96),
      accent: _tone == KitTone.neutral ? null : _tone.solid,
      padding: EdgeInsetsDirectional.fromSTEB(10.w, 8.h, 6.w, 8.h),
      child: Row(
        children: [
          KitIconBadge(_statusIcon, tone: _tone, size: 36),
          SizedBox(width: 10.w),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                context.tr(_statusKey),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.label.copyWith(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (cancelling)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 14.w),
              child: SizedBox.square(
                dimension: 16.r,
                child: const CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.textSecondary,
                ),
              ),
            )
          else if (onCancel != null)
            TextButton(
              onPressed: onCancel,
              style: TextButton.styleFrom(
                foregroundColor: KitTone.crit.color,
                minimumSize: Size(44.r, 44.r),
                padding: EdgeInsets.symmetric(horizontal: 12.w),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12.r),
                ),
              ),
              child: Text(
                context.tr('cancel'),
                style: AppTextStyles.label.copyWith(
                  fontWeight: FontWeight.w700,
                  color: KitTone.crit.color,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DriverCard extends StatelessWidget {
  final DriverModel driver;
  final ServiceRequest request;
  final int etaMinutes;

  const _DriverCard({
    required this.driver,
    required this.request,
    required this.etaMinutes,
  });

  @override
  Widget build(BuildContext context) {
    final servicing = request.status == RequestStatus.inProgress;
    return RoadsideSheet(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              RoadsideAvatar(driver.avatarInitials),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      driver.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.title.copyWith(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Row(
                      children: [
                        Icon(
                          Icons.star_rounded,
                          color: AppColors.statusWarning,
                          size: 15.r,
                        ),
                        SizedBox(width: 3.w),
                        Text(
                          '${driver.rating}',
                          textDirection: TextDirection.ltr,
                          style: AppTextStyles.label.copyWith(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(width: 6.w),
                        Flexible(
                          child: Text(
                            trArgs(context, 'rs_jobs_n', {
                              'n': driver.totalJobs,
                            }),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 12.sp,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      '${driver.vehicleType}  ·  ${driver.vehiclePlate}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption,
                    ),
                  ],
                ),
              ),
              SizedBox(width: 8.w),
              RoadsideSquareButton(
                icon: Icons.phone_rounded,
                tooltip: context.tr('rs_call_driver'),
                tone: KitTone.cyan,
                size: 48,
                onPressed: () =>
                    launchUrl(Uri(scheme: 'tel', path: driver.phone)),
              ),
            ],
          ),
          SizedBox(height: 14.h),
          const Divider(height: 1, color: KitColors.line),
          SizedBox(height: 14.h),
          // ETA, price and service
          Wrap(
            spacing: 8.w,
            runSpacing: 8.h,
            children: [
              KitChip(
                servicing
                    ? context.tr('rs_servicing')
                    : trArgs(context, 'rs_min_away', {'n': etaMinutes}),
                tone: KitTone.cyan,
                icon: servicing ? Icons.build_outlined : Icons.schedule_rounded,
              ),
              KitChip(
                trArgs(context, 'rs_cash_amount', {
                  // What the driver collects: the same amount as the
                  // estimate screen's total and the receipt.
                  'price': roadsideMoney(request.displayPrice),
                }),
                tone: KitTone.orange,
                icon: Icons.payments_outlined,
              ),
              KitChip(
                request.serviceType.localizedLabel(context),
                icon: request.serviceType.icon,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
