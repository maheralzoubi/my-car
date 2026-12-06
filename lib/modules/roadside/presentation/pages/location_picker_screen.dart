import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/ui_kit/ui_kit.dart';
import '../bloc/roadside_bloc.dart';
import '../bloc/roadside_event.dart';
import '../bloc/roadside_state.dart';
import '../widgets/roadside_ui.dart';
import 'price_estimate_screen.dart';
import 'roadside_error_snackbar.dart';

class LocationPickerScreen extends StatefulWidget {
  const LocationPickerScreen({super.key});

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  final Completer<GoogleMapController> _mapController = Completer();
  LatLng _center = const LatLng(24.7136, 46.6753); // Riyadh default
  /// Placeholder sent as the address if none was resolved (unchanged
  /// behavior); shown localized via `rs_move_map` until then.
  static const _unresolvedAddress = 'Move map to set location';
  String _address = _unresolvedAddress;
  bool _loadingLocation = false;
  bool _resolvingAddress = false;
  bool _confirming = false;
  Timer? _addressDebounce;

  @override
  void initState() {
    super.initState();
    _getCurrentLocation();
  }

  @override
  void dispose() {
    _addressDebounce?.cancel();
    super.dispose();
  }

  Future<void> _getCurrentLocation() async {
    setState(() => _loadingLocation = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
          ),
        );
        final latLng = LatLng(pos.latitude, pos.longitude);
        if (!mounted) return;
        setState(() => _center = latLng);
        final ctrl = await _mapController.future;
        ctrl.animateCamera(CameraUpdate.newLatLngZoom(latLng, 16));
        _resolveAddress(latLng);
      }
    } catch (_) {}
    // The user may have left while the GPS fix / permission prompt was open.
    if (mounted) setState(() => _loadingLocation = false);
  }

  void _onCameraMove(CameraPosition position) {
    _center = position.target;
    _addressDebounce?.cancel();
    _addressDebounce = Timer(const Duration(milliseconds: 600), () {
      _resolveAddress(_center);
    });
  }

  Future<void> _resolveAddress(LatLng pos) async {
    if (!mounted) return;
    setState(() => _resolvingAddress = true);
    try {
      final address = await context
          .read<RoadsideBloc>()
          .repository
          .reverseGeocode(pos);
      if (mounted) {
        setState(() {
          _address = address;
          _resolvingAddress = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _address =
              '${pos.latitude.toStringAsFixed(4)}°N, ${pos.longitude.toStringAsFixed(4)}°E';
          _resolvingAddress = false;
        });
      }
    }
  }

  // Navigation happens in the listener once the price estimate arrives, so
  // a failed estimate keeps the user here with an error.
  void _confirm() {
    setState(() => _confirming = true);
    context.read<RoadsideBloc>().add(ConfirmLocation(_center, _address));
  }

  @override
  Widget build(BuildContext context) {
    final shownAddress = _address == _unresolvedAddress
        ? context.tr('rs_move_map')
        : _address;
    return BlocListener<RoadsideBloc, RoadsideState>(
      listenWhen: (prev, curr) =>
          prev.phase != curr.phase || curr.error != null,
      listener: (context, state) {
        if (state.phase == RoadsidePhase.idle) {
          Navigator.of(context).popUntil((r) => r.isFirst);
        } else if (state.phase == RoadsidePhase.estimate) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const PriceEstimateScreen()),
          );
        } else if (state.error != null) {
          setState(() => _confirming = false);
          showRoadsideError(context, state.error!);
        }
      },
      child: Scaffold(
        backgroundColor: KitColors.screen,
        body: Stack(
          children: [
            // Map
            GoogleMap(
              initialCameraPosition: CameraPosition(target: _center, zoom: 15),
              onMapCreated: _mapController.complete,
              onCameraMove: _onCameraMove,
              myLocationEnabled: true,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              mapToolbarEnabled: false,
              style: roadsideDarkMapStyle,
            ),

            // Fixed center pin (its tip marks the chosen point).
            IgnorePointer(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.location_pin,
                      color: AppColors.accentOrange,
                      size: 48.r,
                      shadows: const [
                        Shadow(color: Color(0x99000000), blurRadius: 10),
                      ],
                    ),
                    SizedBox(height: 24.h),
                  ],
                ),
              ),
            ),

            // Top bar
            SafeArea(
              child: Padding(
                padding: EdgeInsets.all(16.r),
                child: Row(
                  children: [
                    RoadsideBackButton(
                      onPressed: () => Navigator.of(context).pop(),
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
                            context.tr('rs_set_location'),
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

            // "My location" button above the address sheet
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        end: 16.w,
                        bottom: 12.h,
                      ),
                      child: RoadsideSquareButton(
                        icon: Icons.my_location_rounded,
                        tooltip: context.tr('rs_my_location'),
                        tone: KitTone.cyan,
                        size: 48,
                        onPressed: _getCurrentLocation,
                        child: _loadingLocation
                            ? SizedBox.square(
                                dimension: 22.r,
                                child: const CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.accentCyan,
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
                  RoadsideSheet(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const KitIconBadge(
                              Icons.location_on_rounded,
                              tone: KitTone.orange,
                            ),
                            SizedBox(width: 12.w),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  KitCaption(context.tr('your_location')),
                                  SizedBox(height: 2.h),
                                  _resolvingAddress
                                      ? Row(
                                          children: [
                                            SizedBox.square(
                                              dimension: 14.r,
                                              child:
                                                  const CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    color: AppColors.accentCyan,
                                                  ),
                                            ),
                                            SizedBox(width: 8.w),
                                            Flexible(
                                              child: Text(
                                                context.tr('detecting_address'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTextStyles.label
                                                    .copyWith(
                                                      color: AppColors
                                                          .textSecondary,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        )
                                      : Text(
                                          shownAddress,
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
                        SizedBox(height: 16.h),
                        KitButton(
                          label: context.tr('rs_confirm_location'),
                          variant: KitButtonVariant.orange,
                          icon: Icons.check_rounded,
                          isLoading: _confirming,
                          onPressed: _confirming ? null : _confirm,
                        ),
                      ],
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
}
