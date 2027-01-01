import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mycar/core/services/ai_mechanic_service.dart';
import 'package:mycar/modules/home/presentation/pages/aiMechanicScreen/ai_mechanic_screen.dart';

import 'helpers/screen_harness.dart';

class _FakeService extends AiMechanicService {
  final calls = <List<AiTurn>>[];
  final replies = <StreamController<String>>[];

  @override
  Stream<String> reply({
    required AiVehicle vehicle,
    required List<AiCode> codes,
    required List<AiTurn> history,
    required String language,
    bool scanned = true,
    AiPurpose purpose = AiPurpose.diagnosis,
    AiInspection? inspection,
  }) {
    calls.add(history);
    final c = StreamController<String>();
    replies.add(c);
    return c.stream;
  }
}

/// A 1×1 PNG: real image bytes, so Image.memory can show it.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  late _FakeService service;
  late List<ImageSource> asked;
  late Uint8List? toReturn;

  setUpAll(loadAppFonts);
  setUp(() {
    service = _FakeService();
    asked = [];
    toReturn = _png;
  });

  Future<Uint8List?> picker(ImageSource source) async {
    asked.add(source);
    return toReturn;
  }

  Future<void> pump(
    WidgetTester tester, {
    Locale locale = en,
    Size size = phonePortrait,
    bool startWithPhoto = false,
  }) async {
    await pumpScreen(
      tester,
      AiMechanicScreen(
        vehicle: const AiVehicle(make: 'Toyota'),
        codes: const [],
        scanned: false,
        service: service,
        pickPhoto: picker,
        startWithPhoto: startWithPhoto,
      ),
      locale: locale,
      size: size,
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String key, {Locale locale = en}) async {
    await tester.tap(find.text(tr(key, locale)));
    await tester.pumpAndSettle();
  }

  testWidgets('photo of a warning light: camera, preview, then sent with the '
      'default question', (tester) async {
    await pump(tester);
    await tapVisible(tester, find.text(tr('ai_photo_light')));
    await tester.pumpAndSettle();
    await choose(tester, 'ai_photo_camera');

    expect(asked, [ImageSource.camera]);
    expect(find.byKey(const ValueKey('ai-attached-photo')), findsOneWidget);
    expect(find.text(tr('ai_photo_ready')), findsOneWidget);

    await tester.tap(find.byTooltip(tr('ai_send')));
    await tester.pump();

    final turn = service.calls.single.single;
    expect(turn.text, tr('ai_photo_default'));
    expect(turn.photo!.mediaType, 'image/png');
    // Shown in the conversation, gone from the composer.
    expect(find.bySemanticsLabel(tr('ai_photo_label')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-attached-photo')), findsNothing);
    await unmount(tester);
  });

  testWidgets('a typed question goes with the photo', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip(tr('ai_photo_attach')));
    await tester.pumpAndSettle();
    await choose(tester, 'ai_photo_gallery');
    expect(asked, [ImageSource.gallery]);

    await tester.enterText(find.byType(TextField), 'Orange light, is it safe?');
    await tester.pump();
    await tester.tap(find.byTooltip(tr('ai_send')));
    await tester.pump();
    expect(service.calls.single.single.text, 'Orange light, is it safe?');
    expect(service.calls.single.single.photo, isNotNull);
    await unmount(tester);
  });

  testWidgets('the photo can be removed before sending', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip(tr('ai_photo_attach')));
    await tester.pumpAndSettle();
    await choose(tester, 'ai_photo_camera');
    await tester.tap(find.byTooltip(tr('ai_photo_remove')));
    await tester.pump();
    expect(find.byKey(const ValueKey('ai-attached-photo')), findsNothing);
    // Nothing to send now: the button is the microphone again.
    expect(find.byTooltip(tr('ai_send')), findsNothing);
    expect(find.byTooltip(tr('ai_voice_ask')), findsOneWidget);
    expect(service.calls, isEmpty);
    await unmount(tester);
  });

  testWidgets('opened for a photo: the choice comes up at once', (tester) async {
    await pump(tester, startWithPhoto: true);
    expect(find.text(tr('ai_photo_camera')), findsOneWidget);
    expect(service.calls, isEmpty, reason: 'no question asked by itself');
    await unmount(tester);
  });

  testWidgets('an unreadable format is refused, with a reason', (tester) async {
    toReturn = Uint8List.fromList([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70]);
    await pump(tester);
    await tester.tap(find.byTooltip(tr('ai_photo_attach')));
    await tester.pumpAndSettle();
    await choose(tester, 'ai_photo_camera');
    expect(find.text(tr('ai_photo_unsupported')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-attached-photo')), findsNothing);
    await unmount(tester);
  });

  testWidgets('no permission: says where to fix it', (tester) async {
    await pumpScreen(
      tester,
      AiMechanicScreen(
        vehicle: const AiVehicle(),
        codes: const [],
        scanned: false,
        service: service,
        pickPhoto: (_) async => throw Exception('denied'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr('ai_photo_attach')));
    await tester.pumpAndSettle();
    await choose(tester, 'ai_photo_camera');
    expect(find.text(tr('ai_photo_failed')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('after ${AiMechanicService.maxPhotos} photos, no more can be '
      'attached', (tester) async {
    await pump(tester);
    for (var i = 0; i < AiMechanicService.maxPhotos; i++) {
      await tester.tap(find.byTooltip(tr('ai_photo_attach')));
      await tester.pumpAndSettle();
      await choose(tester, 'ai_photo_camera');
      await tester.tap(find.byTooltip(tr('ai_send')));
      await tester.pump();
      service.replies.last.add('ok');
      await service.replies.last.close();
      await tester.pump();
    }
    final attach = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.add_a_photo_outlined),
        matching: find.byType(IconButton),
      ),
    );
    expect(attach.onPressed, isNull);
    await unmount(tester);
  });

  for (final locale in [en, ar]) {
    testWidgets('small phone (${locale.languageCode}): photo in the '
        'conversation fits', (tester) async {
      await pump(tester, locale: locale, size: smallPhone);
      await tester.tap(find.byTooltip(tr('ai_photo_attach', locale)));
      await tester.pumpAndSettle();
      await choose(tester, 'ai_photo_camera', locale: locale);
      expectNoException(tester);
      await tester.tap(find.byTooltip(tr('ai_send', locale)));
      await tester.pump();
      service.replies.last.add(locale == ar ? 'لمبة المحرك.' : 'Engine light.');
      await service.replies.last.close();
      await tester.pumpAndSettle();
      expectNoException(tester);
      await unmount(tester);
    });
  }
}
