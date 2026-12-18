import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/services/car_location_service.dart';
import '../../../../../core/theme/app_text_styles.dart';
import '../../../../../core/ui_kit/ui_kit.dart';
import '../../../../../core/utils/map_marker_helper.dart';
import '../../../../roadside/presentation/widgets/roadside_ui.dart';

/// Find Car: a map with the car on it.
///
/// The car's position comes from [CarLocationService]: the phone's own
/// position while the adapter is linked, and the last one when the link
/// ended. With the car linked it is wherever the phone is; otherwise the
/// map shows where it was left, and when, with directions back to it.
class FindCarScreen extends StatefulWidget {
  const FindCarScreen({super.key, this.service, this.onSignal});

  /// Defaults to [CarLocationService.instance].
  final CarLocationService? service;

  /// Flashes the hazards and sounds the horn, when this car can be asked
  /// to. Null hides the button.
  final Future<void> Function()? onSignal;

  @override
  State<FindCarScreen> createState() => _FindCarScreenState();
}

class _FindCarScreenState extends State<FindCarScreen> {
  static const _riyadh = LatLng(24.7136, 46.6753);

  final Completer<GoogleMapController> _map = Completer();
  late final CarLocationService _service =
      widget.service ?? CarLocationService.instance;

  BitmapDescriptor? _carPin;
  bool _locationAllowed = false;
  bool _signalling = false;
  CarFix? _shownFix;

  @override
  void initState() {
    super.initState();
    _shownFix = _service.lastFix;
    _service.addListener(_onCarMoved);
    unawaited(_prepare());
    unawaited(_loadPin());
  }

  @override
  void dispose() {
    _service.removeListener(_onCarMoved);
    super.dispose();
  }

  Future<void> _prepare() async {
    final allowed = await _service.prepare();
    if (mounted) setState(() => _locationAllowed = allowed);
  }

  Future<void> _loadPin() async {
    try {
      final pin = await MapMarkerHelper.buildPin(
        color: AppColors.accentCyan,
        icon: Icons.directions_car_rounded,
      );
      if (mounted) setState(() => _carPin = pin);
    } catch (_) {
      // The default marker still marks the spot.
    }
  }

  void _onCarMoved() {
    if (!mounted) return;
    final fix = _service.lastFix;
    final first = _shownFix == null && fix != null;
    setState(() => _shownFix = fix);
    // Follow the car only the first time it appears, so a driver panning
    // around the map is not pulled back on every fix.
    if (first) unawaited(_centreOnCar());
  }

  Future<void> _centreOnCar() async {
    final fix = _shownFix;
    if (fix == null) return;
    final ctrl = await _map.future;
    await ctrl.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(fix.latitude, fix.longitude), 17),
    );
  }

  Future<void> _signal() async {
    final signal = widget.onSignal;
    if (signal == null || _signalling) return;
    setState(() => _signalling = true);
    try {
      await signal();
    } finally {
      if (mounted) setState(() => _signalling = false);
    }
  }

  /// Walking directions in the phone's own maps app.
  Future<void> _directions() async {
    final fix = _shownFix;
    if (fix == null) return;
    final at = '${fix.latitude},${fix.longitude}';
    final url = defaultTargetPlatform == TargetPlatform.iOS
        ? Uri.https('maps.apple.com', '/', {'daddr': at, 'dirflg': 'w'})
        : Uri.https('www.google.com', '/maps/dir/', {
            'api': '1',
            'destination': at,
            'travelmode': 'walking',
          });
    var opened = false;
    try {
      opened = await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.tr('find_car_no_maps'))),
        );
    }
  }

  /// "Today, 3:42 PM" / "Dec 14, 3:42 PM", in the app's language.
  String _when(DateTime at) {
    final m = MaterialLocalizations.of(context);
    final time = m.formatTimeOfDay(
      TimeOfDay.fromDateTime(at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final now = DateTime.now();
    final sameDay =
        at.year == now.year && at.month == now.month && at.day == now.day;
    final day = sameDay ? context.tr('today') : m.formatShortMonthDay(at);
    return '$day, $time';
  }

  @override
  Widget build(BuildContext context) {
    final fix = _shownFix;
    final car = fix == null ? null : LatLng(fix.latitude, fix.longitude);
    return Scaffold(
      backgroundColor: KitColors.screen,
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: car ?? _riyadh,
              zoom: car == null ? 11 : 17,
            ),
            onMapCreated: _map.complete,
            myLocationEnabled: _locationAllowed,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            style: roadsideDarkMapStyle,
            markers: {
              if (car != null)
                Marker(
                  markerId: const MarkerId('car'),
                  position: car,
                  icon: _carPin ?? BitmapDescriptor.defaultMarker,
                  infoWindow: InfoWindow(title: context.tr('find_car_title')),
                ),
            },
          ),

          // Top bar
          SafeArea(
            child: Padding(
              padding: EdgeInsets.all(16.r),
              child: Row(
                children: [
                  RoadsideBackButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: Container(
                      height: 44.r,
                      alignment: AlignmentDirectional.centerStart,
                      padding: EdgeInsets.symmetric(horizontal: 16.w),
                      decoration: BoxDecoration(
                        color: KitColors.card,
                        borderRadius: BorderRadius.circular(14.r),
                        border: Border.all(color: KitColors.line),
                      ),
                      child: Semantics(
                        header: true,
                        child: Text(
                          context.tr('find_car_title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.label.copyWith(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Re-centre button above the sheet, then the sheet.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (car != null)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        end: 16.w,
                        bottom: 12.h,
                      ),
                      child: RoadsideSquareButton(
                        icon: Icons.directions_car_rounded,
                        tooltip: context.tr('find_car_centre'),
                        tone: KitTone.cyan,
                        size: 48,
                        onPressed: _centreOnCar,
                      ),
                    ),
                  ),
                RoadsideSheet(child: _sheet(fix)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheet(CarFix? fix) {
    final withCar = _service.withCar;
    final (String title, String body, KitTone tone) = switch (fix) {
      null when withCar => (
        context.tr('find_car_locating'),
        context.tr(
          _locationAllowed ? 'find_car_locating_body' : 'find_car_need_location',
        ),
        KitTone.cyan,
      ),
      null => (
        context.tr('find_car_none'),
        context.tr('find_car_none_body'),
        KitTone.neutral,
      ),
      _ when withCar => (
        context.tr('find_car_with_you'),
        context.tr('find_car_with_you_body'),
        KitTone.ok,
      ),
      _ => (
        context.tr('find_car_parked'),
        context
            .tr('find_car_seen_at')
            .replaceAll('{when}', _when(fix.at)),
        KitTone.cyan,
      ),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Row(
            children: [
              KitIconBadge(Icons.directions_car_rounded, tone: tone),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.label.copyWith(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      body,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(fontSize: 12.sp),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (fix != null && !withCar) ...[
          SizedBox(height: 16.h),
          KitButton(
            label: context.tr('find_car_directions'),
            icon: Icons.directions_walk_rounded,
            onPressed: _directions,
          ),
        ],
        if (widget.onSignal != null) ...[
          SizedBox(height: 10.h),
          KitButton(
            label: context.tr('find_car_signal'),
            icon: Icons.campaign_rounded,
            variant: KitButtonVariant.raised,
            isLoading: _signalling,
            onPressed: _signalling ? null : _signal,
          ),
        ],
      ],
    );
  }
}
