import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mycar/core/services/car_location_service.dart';
import 'package:mycar/core/services/obd_adapter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_position_source.dart';

final _parking = CarFix(24.7743, 46.7386, DateTime(2026, 12, 16, 9, 30));
final _office = CarFix(24.6905, 46.6850, DateTime(2026, 12, 16, 10, 5));

void main() {
  late FakePositionSource source;
  late StreamController<OBDConnectionState> link;
  late CarLocationService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    source = FakePositionSource();
    link = StreamController<OBDConnectionState>.broadcast();
    service = CarLocationService(source: source)..follow(link.stream);
  });

  tearDown(() async {
    service.dispose();
    await link.close();
    await source.dispose();
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('follows the phone while the adapter is linked', () async {
    link.add(OBDConnectionState.connected);
    await settle();
    expect(service.withCar, isTrue);
    expect(source.watching, isTrue);

    source.move(_parking);
    await settle();
    source.move(_office);
    await settle();
    expect(service.lastFix, _office);
  });

  test('keeps the last fix when the link ends, and stops the GPS', () async {
    link.add(OBDConnectionState.connected);
    await settle();
    source.move(_parking);
    await settle();

    link.add(OBDConnectionState.lost);
    await settle();
    expect(service.withCar, isFalse);
    expect(source.watching, isFalse);
    expect(service.lastFix, _parking);
  });

  test('the saved spot survives a restart', () async {
    link.add(OBDConnectionState.connected);
    await settle();
    source.move(_parking);
    await settle();
    link.add(OBDConnectionState.disconnected);
    await settle();

    final restarted = CarLocationService(source: FakePositionSource());
    await restarted.load();
    expect(restarted.lastFix, _parking);
    restarted.dispose();
  });

  test('never prompts for location in the background', () async {
    source.allowed = false;
    link.add(OBDConnectionState.connected);
    await settle();
    expect(source.watching, isFalse);
    expect(source.permissionRequests, 0);
    expect(service.lastFix, isNull);
  });

  test('opening Find Car with the car linked takes a fix right away',
      () async {
    source.now = _parking;
    link.add(OBDConnectionState.connected);
    await settle();

    expect(await service.prepare(), isTrue);
    expect(source.permissionRequests, 1);
    expect(service.lastFix, _parking);
  });

  test('opening Find Car away from the car keeps where it was left',
      () async {
    link.add(OBDConnectionState.connected);
    await settle();
    source.move(_parking);
    await settle();
    link.add(OBDConnectionState.disconnected);
    await settle();

    // The phone is somewhere else now: that is not where the car is.
    source.now = _office;
    await service.prepare();
    expect(source.currentCalls, 0);
    expect(service.lastFix, _parking);
  });

  test('a fix from an older session does not replace a newer one',
      () async {
    SharedPreferences.setMockInitialValues({
      'car_location.last_fix':
          '{"lat":1.0,"lng":2.0,"at":"2026-01-01T00:00:00.000Z"}',
    });
    link.add(OBDConnectionState.connected);
    await settle();
    source.move(_parking);
    await settle();
    await service.load();
    expect(service.lastFix, _parking);
  });
}
