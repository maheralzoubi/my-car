import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'obd_adapter.dart' show OBDConnectionState;

/// Where the car was, and when.
@immutable
class CarFix {
  const CarFix(this.latitude, this.longitude, this.at);

  final double latitude;
  final double longitude;
  final DateTime at;

  Map<String, Object> toJson() => {
    'lat': latitude,
    'lng': longitude,
    'at': at.toUtc().toIso8601String(),
  };

  static CarFix? fromJson(Object? json) {
    if (json is! Map) return null;
    final lat = json['lat'];
    final lng = json['lng'];
    final at = DateTime.tryParse('${json['at']}');
    if (lat is! num || lng is! num || at == null) return null;
    return CarFix(lat.toDouble(), lng.toDouble(), at.toLocal());
  }

  @override
  bool operator ==(Object other) =>
      other is CarFix &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.at == at;

  @override
  int get hashCode => Object.hash(latitude, longitude, at);
}

/// The phone's position, as far as [CarLocationService] needs it.
abstract class PositionSource {
  /// Location may be read without asking. Never shows a prompt: tracking
  /// runs in the background of a connection and must not interrupt it.
  Future<bool> hasPermission();

  /// Asks for location if it has not been decided. Only called from a
  /// screen the driver opened to see where the car is.
  Future<bool> requestPermission();

  /// One fix now, or null when the phone cannot get one.
  Future<CarFix?> current();

  /// Fixes as the phone moves, until the subscription is cancelled.
  Stream<CarFix> watch();
}

class GeolocatorPositionSource implements PositionSource {
  const GeolocatorPositionSource();

  @override
  Future<bool> hasPermission() async {
    try {
      final p = await Geolocator.checkPermission();
      return p == LocationPermission.whileInUse ||
          p == LocationPermission.always;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) {
        p = await Geolocator.requestPermission();
      }
      return p == LocationPermission.whileInUse ||
          p == LocationPermission.always;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<CarFix?> current() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      return CarFix(p.latitude, p.longitude, p.timestamp.toLocal());
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<CarFix> watch() => Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      // A parking spot, not a route: a new fix every 15 m is plenty and
      // keeps the GPS from writing on every wobble.
      distanceFilter: 15,
    ),
  ).map((p) => CarFix(p.latitude, p.longitude, p.timestamp.toLocal()));
}

/// Remembers where the car is.
///
/// The OBD port cannot tell us where the car is — no maker exposes its GPS
/// over diagnostics. But the adapter only links over Bluetooth, so while
/// it is connected the phone is in or next to the car: the phone's
/// position *is* the car's. That position is followed for as long as the
/// link lasts, and the last one is kept when it ends — the driver walked
/// away, or switched the car off — as where the car was left.
class CarLocationService extends ChangeNotifier {
  CarLocationService({PositionSource source = const GeolocatorPositionSource()})
    : _source = source;

  static CarLocationService _instance = CarLocationService();
  static CarLocationService get instance => _instance;

  @visibleForTesting
  static set instance(CarLocationService service) => _instance = service;

  static const _prefsKey = 'car_location.last_fix';

  final PositionSource _source;

  CarFix? _lastFix;
  bool _withCar = false;
  StreamSubscription<OBDConnectionState>? _states;
  StreamSubscription<CarFix>? _positions;

  /// The last place the car was seen. Null until the adapter has been
  /// connected once with location allowed.
  CarFix? get lastFix => _lastFix;

  /// The adapter is linked right now, so the car is where the phone is.
  bool get withCar => _withCar;

  /// Reads the saved fix. Safe to call more than once.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return;
      final fix = CarFix.fromJson(jsonDecode(raw));
      // A fix taken while this session was running is newer.
      if (fix != null && _lastFix == null) {
        _lastFix = fix;
        notifyListeners();
      }
    } catch (_) {
      // An unreadable fix is the same as none.
    }
  }

  /// Follows the adapter link: tracks the phone while it is connected.
  /// [connectedNow] covers a link that was up before this was called.
  void follow(
    Stream<OBDConnectionState> states, {
    bool connectedNow = false,
  }) {
    unawaited(_states?.cancel());
    _states = states.listen(_onLinkState);
    if (connectedNow) _onLinkState(OBDConnectionState.connected);
  }

  void _onLinkState(OBDConnectionState s) {
    switch (s) {
      case OBDConnectionState.connected:
        _setWithCar(true);
        unawaited(_startTracking());
      case OBDConnectionState.disconnected:
      case OBDConnectionState.lost:
      case OBDConnectionState.failed:
        _setWithCar(false);
        _stopTracking();
      case OBDConnectionState.connecting:
        break;
    }
  }

  void _setWithCar(bool value) {
    if (_withCar == value) return;
    _withCar = value;
    notifyListeners();
  }

  Future<void> _startTracking() async {
    if (_positions != null) return;
    if (!await _source.hasPermission()) return;
    // The link may have ended while permission was being checked.
    if (!_withCar || _positions != null) return;
    _positions = _source.watch().listen(
      (fix) => unawaited(record(fix)),
      // GPS off or the permission withdrawn: keep the last good fix.
      onError: (Object _) {},
    );
  }

  void _stopTracking() {
    unawaited(_positions?.cancel());
    _positions = null;
  }

  /// Called when the driver opens Find Car: asks for location if needed
  /// and, with the car linked, takes a fix now rather than waiting for the
  /// phone to move. Returns whether location is allowed.
  Future<bool> prepare() async {
    final allowed = await _source.requestPermission();
    if (!allowed || !_withCar) return allowed;
    unawaited(_startTracking());
    final fix = await _source.current();
    if (fix != null && _withCar) await record(fix);
    return allowed;
  }

  /// Keeps [fix] as where the car is.
  Future<void> record(CarFix fix) async {
    _lastFix = fix;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(fix.toJson()));
    } catch (_) {
      // Still known for this session.
    }
  }

  @override
  void dispose() {
    unawaited(_states?.cancel());
    _stopTracking();
    super.dispose();
  }
}
