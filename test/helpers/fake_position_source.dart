import 'dart:async';

import 'package:mycar/core/services/car_location_service.dart';

/// A [PositionSource] the test drives by hand.
class FakePositionSource implements PositionSource {
  FakePositionSource({this.allowed = true, this.now});

  /// Location permission, before and after asking.
  bool allowed;

  /// What [current] returns.
  CarFix? now;

  int permissionRequests = 0;
  int currentCalls = 0;

  final _fixes = StreamController<CarFix>.broadcast();

  /// Someone is listening to [watch] right now.
  bool get watching => _fixes.hasListener;

  /// Sends [fix] to whoever is watching.
  void move(CarFix fix) => _fixes.add(fix);

  @override
  Future<bool> hasPermission() async => allowed;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return allowed;
  }

  @override
  Future<CarFix?> current() async {
    currentCalls++;
    return now;
  }

  @override
  Stream<CarFix> watch() => _fixes.stream;

  Future<void> dispose() => _fixes.close();
}
