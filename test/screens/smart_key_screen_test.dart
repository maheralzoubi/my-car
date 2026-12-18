import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/services/car_location_service.dart';
import 'package:mycar/core/services/obd_service.dart';
import 'package:mycar/modules/home/presentation/pages/findCarScreen/find_car_screen.dart';
import 'package:mycar/modules/home/presentation/pages/smartKeyScreen/smart_key_screen.dart';

import '../helpers/fake_obd_adapter.dart';
import '../helpers/fake_position_source.dart';
import 'find_car_screen_test.dart' show mockMapViews;
import 'helpers/screen_harness.dart';

Future<void> _pump(
  WidgetTester tester, {
  Locale locale = en,
  Size size = phonePortrait,
  bool pushed = false,
}) => pumpScreen(
  tester,
  const SmartKeyScreen(),
  locale: locale,
  size: size,
  pushed: pushed,
);

Finder _lockIcons() => find.byIcon(Icons.lock);
Finder _powerIcons() => find.byIcon(Icons.power_settings_new);

void main() {
  late FakeOBDAdapter fake;

  setUpAll(loadAppFonts);
  setUp(() {
    fake = FakeOBDAdapter();
    OBDService.setTestAdapter(fake); // not initialized = no vehicle link
    // Find Car opens a map: keep it off the real GPS.
    CarLocationService.instance = CarLocationService(
      source: FakePositionSource(allowed: false),
    );
  });
  tearDown(() => fake.dispose());

  group('central locking', () {
    // A BMW VIN: WBA… decodes to BMW, the one maker with a locking
    // command confirmed on a real car.
    const bmwVin = 'WBALW7C54BC123456';

    Future<void> connect({String? vin = bmwVin}) async {
      fake.vinToReturn = vin;
      await OBDService.instance.initialize(MockBluetoothDevice());
    }

    testWidgets('a confirmed unlock sends the command and moves the screen', (
      tester,
    ) async {
      await connect();
      fake.lockResult = const CommandResult(CommandStatus.done);
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Live'), findsOneWidget);
      await tester.tap(find.text('Unlock'));
      await tester.pump(const Duration(seconds: 1));

      expect(fake.lockCommands, [false]);
      expect(find.text('Doors unlocked.'), findsOneWidget);
      // The lock overlay is gone: the car confirmed it.
      expect(find.text('Unlocked'), findsOneWidget);
      // Let the snack bar's own timer run out before the tree is torn down.
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('a refused command leaves the car shown as locked and says '
        'what the module answered', (tester) async {
      await connect();
      fake.lockResult = const CommandResult(
        CommandStatus.refused,
        '6F1/00 → 7F 2E 33 securityAccessDenied',
      );
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.text('Unlock'));
      await tester.pump(const Duration(seconds: 1));

      expect(fake.lockCommands, [false]);
      // Still locked — the screen must not animate a lock that failed.
      expect(find.text('Locked'), findsOneWidget);
      expect(
        find.textContaining('securityAccessDenied', findRichText: true),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('the screen follows the car: locks read as shut show locked '
        'even though no button was pressed', (tester) async {
      await connect();
      fake.lockStatusToReturn = const {
        CarLock.driver: DoorLock.locked,
        CarLock.passenger: DoorLock.secured,
        CarLock.driverRear: DoorLock.locked,
        CarLock.passengerRear: DoorLock.locked,
        CarLock.tailgate: DoorLock.locked,
        CarLock.rearScreen: DoorLock.unknown,
      };
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      // The rear screen is not a door: an unknown there must not read as
      // "a door is open".
      expect(find.text('Locked'), findsOneWidget);
    });

    testWidgets('a door the car reports unlocked shows unlocked, whatever '
        'the last command was', (tester) async {
      await connect();
      fake.lockStatusToReturn = const {
        CarLock.driver: DoorLock.locked,
        CarLock.passenger: DoorLock.unlocked, // did not actually lock
        CarLock.driverRear: DoorLock.locked,
        CarLock.passengerRear: DoorLock.locked,
        CarLock.tailgate: DoorLock.locked,
        CarLock.rearScreen: DoorLock.locked,
      };
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Unlocked'), findsOneWidget);
    });

    testWidgets('find car opens the map, where flash & honk sends the '
        'maker commands', (tester) async {
      mockMapViews(tester);
      await connect();
      fake.actionResult = const CommandResult(CommandStatus.done);
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.text('Find Car'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(FindCarScreen), findsOneWidget);
      // Opening the map alone does not touch the car.
      expect(fake.actionsRun, isEmpty);

      await tester.tap(find.text('Flash & honk'));
      await tester.pump(const Duration(seconds: 1));
      expect(fake.actionsRun, [CarAction.findCar]);
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('find car on a car with no such command: map, no honk', (
      tester,
    ) async {
      mockMapViews(tester);
      await connect(vin: null);
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.text('Find Car'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(FindCarScreen), findsOneWidget);
      expect(find.text('Flash & honk'), findsNothing);
    });

    testWidgets('every action the car supports gets a tile, and opening '
        'the windows sends straight away', (tester) async {
      await connect();
      fake.actionResult = const CommandResult(CommandStatus.done);
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      for (final label in [
        'Find Car',
        'Windows Down',
        'Windows Up',
        'Wipers',
        'Wheel Heater',
        'Seat Heater',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }

      await tester.tap(find.text('Windows Down'));
      await tester.pump(const Duration(seconds: 1));
      expect(fake.actionsRun, [CarAction.windowsOpen]);
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('closing the windows asks first: cancelling sends nothing', (
      tester,
    ) async {
      await connect();
      fake.actionResult = const CommandResult(CommandStatus.done);
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.text('Windows Up'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Close all windows?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(seconds: 1));
      expect(fake.actionsRun, isEmpty);
    });

    testWidgets('closing the windows sends once confirmed', (tester) async {
      await connect();
      fake.actionResult = const CommandResult(CommandStatus.done);
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.text('Windows Up'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Send'));
      await tester.pump(const Duration(seconds: 1));

      expect(fake.actionsRun, [CarAction.windowsClose]);
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('a car with no known actions shows only Find Car (a map, '
        'so every car has it) and the climate demo tile', (tester) async {
      await connect(vin: 'JTDKN3DU0A0123456'); // Toyota
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Windows Down'), findsNothing);
      expect(find.text('Find Car'), findsOneWidget);
      expect(find.text('Climate'), findsOneWidget);
    });

    testWidgets('an unverified command (Toyota) asks first; cancelling '
        'sends nothing', (tester) async {
      await connect(vin: 'JTDKN3DU0A0123456'); // Toyota
      fake.lockResult = const CommandResult(CommandStatus.done);
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Live'), findsOneWidget);
      await tester.tap(find.text('Unlock'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Not yet confirmed on this car'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(seconds: 1));

      expect(fake.lockCommands, isEmpty);
    });

    testWidgets('an unverified command, once accepted, is sent and the '
        'driver is told to check the doors — asked only once', (tester) async {
      await connect(vin: 'JTDKN3DU0A0123456'); // Toyota
      fake.lockResult = const CommandResult(CommandStatus.done);
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.text('Unlock'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Send'));
      await tester.pump(const Duration(seconds: 1));

      expect(fake.lockCommands, [false]);
      expect(
        find.textContaining('Check the doors yourself', findRichText: true),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 9));

      await tester.tap(find.text('Lock'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Not yet confirmed on this car'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(fake.lockCommands, [false, true]);
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('a maker with no locking command stays a demo and sends '
        'nothing', (tester) async {
      await connect(vin: '1FADP3F20EL123456'); // Ford
      await _pump(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Demo'), findsOneWidget);
      await tester.tap(find.text('Unlock'));
      await tester.pump(const Duration(seconds: 1));

      expect(fake.lockCommands, isEmpty);
      expect(
        find.textContaining('only animate', findRichText: true),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('without an adapter nothing is sent and the screen says to '
        'connect one', (tester) async {
      await _pump(tester); // never initialized
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Demo'), findsOneWidget);
      await tester.tap(find.text('Unlock'));
      await tester.pump(const Duration(seconds: 1));

      expect(fake.lockCommands, isEmpty);
      expect(
        find.textContaining('Connect the adapter', findRichText: true),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 9));
    });
  });

  group('rendering', () {
    for (final locale in [en, ar]) {
      testWidgets('renders at phone size (${locale.languageCode})', (
        tester,
      ) async {
        await _pump(tester, locale: locale);
        expectNoException(tester);

        for (final key in [
          'smart_key_title',
          'lock',
          'unlock',
          'start_engine',
          'quick_actions',
          'climate',
          'find_car',
        ]) {
          expect(find.text(tr(key, locale)), findsOneWidget, reason: key);
        }
        expect(
          directionAt(tester, find.byType(SmartKeyScreen)),
          locale == ar ? TextDirection.rtl : TextDirection.ltr,
        );
        await unmount(tester);
      });
    }

    testWidgets('small phone, Arabic: no overflow', (tester) async {
      await _pump(tester, locale: ar, size: smallPhone);
      expectNoException(tester);
      await unmount(tester);
    });

    testWidgets('Arabic UI shows no untranslated English copy', (tester) async {
      await _pump(tester, locale: ar);
      expect(englishLeaks(tester), isEmpty);
      await unmount(tester);
    });

    testWidgets('does not claim "connected" without a vehicle link', (
      tester,
    ) async {
      expect(OBDService.instance.isInitialized, isFalse);
      await _pump(tester);
      expect(find.text(tr('connected')), findsNothing);
      await unmount(tester);
    });
  });

  group('lock / unlock / engine', () {
    testWidgets('starts locked: car shows the lock overlay', (tester) async {
      await _pump(tester);
      // Car overlay + lock button.
      expect(_lockIcons(), findsNWidgets(2));
      // Engine button only, no running indicator.
      expect(_powerIcons(), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('engine cannot start while locked', (tester) async {
      await _pump(tester);
      await tapVisible(tester, find.text(tr('start_engine')));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text(tr('start_engine')), findsOneWidget);
      expect(find.text(tr('stop_engine')), findsNothing);
      expect(_powerIcons(), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('locked: start engine is a disabled button with a visible '
        'reason; unlocking enables it', (tester) async {
      await _pump(tester);
      final button = find.bySemanticsLabel(tr('start_engine'));
      expect(
        tester.getSemantics(button),
        matchesSemantics(
          isButton: true,
          hasEnabledState: true,
          label: tr('start_engine'),
        ),
      );
      expect(find.text(tr('smart_key_unlock_first')), findsOneWidget);

      await tapVisible(tester, find.text(tr('unlock')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.getSemantics(button),
        matchesSemantics(
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true, // screen readers can press it once unlocked
          label: tr('start_engine'),
        ),
      );
      expect(find.text(tr('smart_key_unlock_first')), findsNothing);
      await unmount(tester);
    });

    testWidgets('unlock removes the lock overlay', (tester) async {
      await _pump(tester);
      await tapVisible(tester, find.text(tr('unlock')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_lockIcons(), findsOneWidget); // lock button only
      await unmount(tester);
    });

    testWidgets('unlocked: start then stop the engine', (tester) async {
      await _pump(tester);
      await tapVisible(tester, find.text(tr('unlock')));
      await tapVisible(tester, find.text(tr('start_engine')));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text(tr('stop_engine')), findsOneWidget);
      expect(_powerIcons(), findsNWidgets(2)); // + running indicator

      await tapVisible(tester, find.text(tr('stop_engine')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(tr('start_engine')), findsOneWidget);
      expect(_powerIcons(), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('locking while running also stops the engine', (tester) async {
      await _pump(tester);
      await tapVisible(tester, find.text(tr('unlock')));
      await tapVisible(tester, find.text(tr('start_engine')));
      await tapVisible(tester, find.text(tr('lock')));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text(tr('start_engine')), findsOneWidget);
      expect(_lockIcons(), findsNWidgets(2));
      expect(_powerIcons(), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('works in Arabic (RTL)', (tester) async {
      await _pump(tester, locale: ar);
      await tapVisible(tester, find.text(tr('unlock', ar)));
      await tapVisible(tester, find.text(tr('start_engine', ar)));
      await tester.pump(const Duration(milliseconds: 300));
      expectNoException(tester);
      expect(find.text(tr('stop_engine', ar)), findsOneWidget);
      await unmount(tester);
    });
  });

  group('navigation', () {
    testWidgets('back arrow pops', (tester) async {
      await _pump(tester, pushed: true);
      await tester.tap(find.byIcon(Icons.arrow_back));
      // The pulse animation never settles; pump through the transition.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SmartKeyScreen), findsNothing);
      expect(find.text(launcherText), findsOneWidget);
    });
  });

  // Independent re-check of the smart-key fix.
  group('double-check', () {
    for (final locale in [en, ar]) {
      testWidgets('status pill says Demo, never Connected '
          '(${locale.languageCode})', (tester) async {
        await _pump(tester, locale: locale);
        expect(find.text(tr('smart_key_demo', locale)), findsOneWidget);
        expect(find.text(tr('connected', locale)), findsNothing);
        expect(find.text(tr('connected', en)), findsNothing);
        expect(find.text('Connected'), findsNothing);
        await unmount(tester);
      });
    }

    testWidgets('still Demo after the lock / engine controls are used', (
      tester,
    ) async {
      await _pump(tester);
      await tapVisible(tester, find.text(tr('unlock')));
      await tapVisible(tester, find.text(tr('start_engine')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(tr('smart_key_demo')), findsOneWidget);
      expect(find.text(tr('connected')), findsNothing);
      await unmount(tester);
    });

    testWidgets('find car opens the map even with no adapter', (
      tester,
    ) async {
      mockMapViews(tester);
      await _pump(tester);
      await tapVisible(tester, find.text(tr('find_car')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(FindCarScreen), findsOneWidget);
      expect(find.text(tr('find_car_signal')), findsNothing);
      await unmount(tester);
    });

    testWidgets('quick actions respond instead of a dead tap', (tester) async {
      await _pump(tester);
      for (final key in ['climate']) {
        await tapVisible(tester, find.text(tr(key)));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(SnackBar), findsOneWidget, reason: key);
        ScaffoldMessenger.of(
          tester.element(find.byType(SmartKeyScreen)),
        ).removeCurrentSnackBar();
        await tester.pump(const Duration(milliseconds: 300));
      }
      await unmount(tester);
    });

    for (final locale in [en, ar]) {
      for (final size in [phonePortrait, smallPhone]) {
        testWidgets('no overflow ${size.width.toInt()}x${size.height.toInt()} '
            '(${locale.languageCode}), engine running', (tester) async {
          await _pump(tester, locale: locale, size: size);
          expectNoException(tester);
          await tapVisible(tester, find.text(tr('unlock', locale)));
          await tapVisible(tester, find.text(tr('start_engine', locale)));
          await tester.pump(const Duration(milliseconds: 300));
          expectNoException(tester);
          await unmount(tester);
        });
      }
    }
  });
}
