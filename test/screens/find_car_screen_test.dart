import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:mycar/core/services/car_location_service.dart';
import 'package:mycar/core/services/obd_adapter.dart';
import 'package:mycar/modules/home/presentation/pages/findCarScreen/find_car_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_position_source.dart';
import 'helpers/screen_harness.dart';

/// Answers the platform-view calls [GoogleMap] makes, so it renders as an
/// empty texture.
void mockMapViews(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
    call,
  ) async {
    switch (call.method) {
      case 'create':
        return 1;
      case 'resize':
        final args = call.arguments as Map;
        return {'width': args['width'], 'height': args['height']};
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      null,
    ),
  );
}

void main() {
  late FakePositionSource source;
  late StreamController<OBDConnectionState> link;
  late CarLocationService service;

  setUpAll(loadAppFonts);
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

  Future<void> pump(
    WidgetTester tester, {
    Locale locale = en,
    Size size = phonePortrait,
    Future<void> Function()? onSignal,
  }) async {
    mockMapViews(tester);
    await pumpScreen(
      tester,
      FindCarScreen(service: service, onSignal: onSignal),
      locale: locale,
      size: size,
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Marker? carMarker(WidgetTester tester) {
    final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
    return map.markers.where((m) => m.markerId.value == 'car').firstOrNull;
  }

  testWidgets('nothing saved yet: says how to get a spot, no pin', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text(tr('find_car_none')), findsOneWidget);
    expect(find.text(tr('find_car_directions')), findsNothing);
    expect(carMarker(tester), isNull);
    expectNoException(tester);
    await unmount(tester);
  });

  testWidgets('parked: pins where the car was left, with directions', (
    tester,
  ) async {
    await service.record(CarFix(24.7743, 46.7386, DateTime.now()));
    await pump(tester);

    expect(find.text(tr('find_car_parked')), findsOneWidget);
    expect(find.textContaining('Last seen Today'), findsOneWidget);
    expect(find.text(tr('find_car_directions')), findsOneWidget);
    expect(carMarker(tester)?.position, const LatLng(24.7743, 46.7386));
    // The phone's own position is not the car's while away from it.
    expect(source.currentCalls, 0);
    await unmount(tester);
  });

  testWidgets('linked: the car is where the phone is', (tester) async {
    source.now = CarFix(24.7, 46.6, DateTime.now());
    link.add(OBDConnectionState.connected);
    await tester.pump();
    await pump(tester);

    expect(find.text(tr('find_car_with_you')), findsOneWidget);
    expect(carMarker(tester)?.position, const LatLng(24.7, 46.6));
    expect(find.text(tr('find_car_directions')), findsNothing);
    await unmount(tester);
  });

  testWidgets('flash & honk only when the car can, and it calls through', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text(tr('find_car_signal')), findsNothing);
    await unmount(tester);

    var signalled = 0;
    await pump(tester, onSignal: () async => signalled++);
    await tester.tap(find.text(tr('find_car_signal')));
    await tester.pump();
    expect(signalled, 1);
    await unmount(tester);
  });

  for (final locale in [en, ar]) {
    for (final size in [phonePortrait, smallPhone]) {
      testWidgets('no overflow ${size.width.toInt()}x${size.height.toInt()} '
          '(${locale.languageCode})', (tester) async {
        await service.record(CarFix(24.7743, 46.7386, DateTime(2026, 12, 1)));
        await pump(
          tester,
          locale: locale,
          size: size,
          onSignal: () async {},
        );
        expectNoException(tester);
        if (locale == ar) {
          expect(find.text(tr('find_car_parked', ar)), findsOneWidget);
          expect(englishLeaks(tester), isEmpty);
        }
        await unmount(tester);
      });
    }
  }
}
