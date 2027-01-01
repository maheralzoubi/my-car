import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mycar/core/services/ai_mechanic_service.dart';
import 'package:mycar/core/services/ai_voice.dart';
import 'package:mycar/modules/home/presentation/pages/aiMechanicScreen/ai_mechanic_screen.dart';

import 'helpers/screen_harness.dart';

class _Service extends AiMechanicService {
  final calls = <List<AiTurn>>[];
  final replies = <StreamController<String>>[];
  List<String>? codesSent;
  String? languageSent;
  late Completer<String> heard;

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

  @override
  Future<String> transcribe(
    Uint8List recording, {
    required String language,
    List<String> codes = const [],
  }) {
    codesSent = codes;
    languageSent = language;
    return heard.future;
  }
}

class _Recorder extends AiVoiceRecorder {
  bool allowed = true;
  bool recording = false;
  int cancelled = 0;

  @override
  Future<bool> start() async => recording = allowed;

  @override
  Future<Uint8List?> stop() async {
    recording = false;
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<void> cancel() async {
    if (recording) cancelled++;
    recording = false;
  }

  @override
  Future<void> dispose() async {}
}

class _Speaker extends AiSpeaker {
  final said = <String>[];
  Completer<bool>? _talking;
  bool hasVoice = true;

  bool get talking => _talking != null && !_talking!.isCompleted;
  void finish() => _talking!.complete(true);

  @override
  Future<bool> speak(String text) {
    if (!hasVoice) return Future.value(false);
    said.add(text);
    return (_talking = Completer()).future;
  }

  @override
  Future<void> stop() async {
    if (talking) _talking!.complete(true);
  }
}

void main() {
  late _Service service;
  late _Recorder recorder;
  late _Speaker speaker;

  setUpAll(loadAppFonts);
  setUp(() {
    service = _Service();
    recorder = _Recorder();
    speaker = _Speaker();
  });

  Future<void> pump(WidgetTester tester, {Locale locale = en, Size? size}) async {
    // Made here, not in setUp: it must complete on the test's fake clock.
    service.heard = Completer();
    await pumpScreen(
      tester,
      AiMechanicScreen(
        vehicle: const AiVehicle(make: 'BMW', year: '2014'),
        codes: const [AiCode('P0301')],
        // Open quietly: no first question to answer.
        scanned: false,
        service: service,
        recorder: recorder,
        speaker: speaker,
      ),
      locale: locale,
      size: size ?? phonePortrait,
    );
    await tester.pump();
  }

  Future<void> record(WidgetTester tester, {Locale locale = en}) async {
    await tester.tap(find.byTooltip(tr('ai_voice_ask', locale)));
    await tester.pump();
    await tester.pump();
  }

  Future<void> answer(WidgetTester tester, String text) async {
    service.replies.last.add(text);
    await tester.pump();
    await service.replies.last.close();
    await tester.pump();
  }

  String listening(String t, [Locale locale = en]) =>
      tr('ai_voice_listening', locale).replaceAll('{t}', t);

  for (final locale in [en, ar]) {
    testWidgets('asked aloud, answered aloud (${locale.languageCode})', (
      tester,
    ) async {
      await pump(tester, locale: locale, size: const Size(320, 568));
      await record(tester, locale: locale);
      expect(find.text(listening('0:00', locale)), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text(listening('0:03', locale)), findsOneWidget);

      await tester.tap(find.byTooltip(tr('ai_voice_send', locale)));
      await tester.pump();
      expect(find.text(tr('ai_voice_transcribing', locale)), findsOneWidget);
      service.heard.complete('كود 0301 هل أقدر أسوق؟');
      await tester.pump();
      await tester.pump();

      expect(service.codesSent, ['P0301']);
      expect(service.languageSent, locale.languageCode);
      final asked = service.calls.single.single;
      expect(asked.text, 'كود P0301 هل أقدر أسوق؟');
      expect(asked.spoken, isTrue);
      expect(asked.toJson()['spoken'], true);

      await answer(tester, 'سق بهدوء إلى الورشة.');
      expect(speaker.said, ['سق بهدوء إلى الورشة.']);
      expect(find.text(tr('ai_voice_stop', locale)), findsOneWidget);
      speaker.finish();
      await tester.pump();
      expect(find.text(tr('ai_voice_listen', locale)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  }

  testWidgets('a typed question is answered silently, until Listen is tapped', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'Can I drive?');
    await tester.pump();
    expect(find.byTooltip(tr('ai_voice_ask')), findsNothing);
    await tester.tap(find.byTooltip(tr('ai_send')));
    await tester.pump();
    await answer(tester, 'Yes, gently.');
    expect(speaker.said, isEmpty);

    await tapVisible(tester, find.text(tr('ai_voice_listen')));
    await tester.pump();
    expect(speaker.said, ['Yes, gently.']);
    await tapVisible(tester, find.text(tr('ai_voice_stop')));
    await tester.pump();
    expect(speaker.talking, isFalse);
    await unmount(tester);
  });

  testWidgets('cancelling throws the recording away', (tester) async {
    await pump(tester);
    await record(tester);
    await tester.tap(find.byTooltip(tr('ai_voice_cancel')));
    await tester.pump();
    expect(recorder.cancelled, 1);
    expect(service.codesSent, isNull);
    expect(find.byTooltip(tr('ai_voice_ask')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('stops by itself at the limit', (tester) async {
    await pump(tester);
    await record(tester);
    await tester.pump(AiMechanicService.maxRecording);
    await tester.pump();
    expect(find.text(tr('ai_voice_transcribing')), findsOneWidget);
    service.heard.complete('hi');
    await tester.pump();
    await tester.pump();
    expect(service.calls, hasLength(1));
    await unmount(tester);
  });

  testWidgets('the microphone stops when the app goes to the background', (
    tester,
  ) async {
    await pump(tester);
    await record(tester);
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(recorder.recording, isFalse);
    expect(recorder.cancelled, 1);
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    await unmount(tester);
  });

  testWidgets('leaving the chat stops the microphone', (tester) async {
    await pump(tester);
    await record(tester);
    await unmount(tester);
    expect(recorder.recording, isFalse);
  });

  testWidgets('says why when it cannot listen or hear', (tester) async {
    recorder.allowed = false;
    await pump(tester);
    await record(tester);
    expect(find.text(tr('ai_voice_no_mic')), findsOneWidget);

    recorder.allowed = true;
    Future<void> hear(void Function() result) async {
      service.heard = Completer();
      await record(tester);
      await tester.tap(find.byTooltip(tr('ai_voice_send')));
      await tester.pump();
      result();
      await tester.pumpAndSettle();
    }

    await hear(() => service.heard.complete(''));
    expect(find.text(tr('ai_voice_nothing_heard')), findsOneWidget);
    for (final (failure, key) in [
      (AiFailure.notConfigured, 'ai_voice_error_notConfigured'),
      (AiFailure.rateLimited, 'ai_error_rateLimited'),
      (AiFailure.unavailable, 'ai_voice_error_failed'),
    ]) {
      await hear(
        () => service.heard.completeError(AiMechanicException(failure)),
      );
      expect(find.text(tr(key)), findsOneWidget, reason: key);
    }
    expect(service.calls, isEmpty);
    await unmount(tester);
  });

  testWidgets('a phone without the voice says so', (tester) async {
    speaker.hasVoice = false;
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'Can I drive?');
    await tester.pump();
    await tester.tap(find.byTooltip(tr('ai_send')));
    await tester.pump();
    await answer(tester, 'Yes.');
    await tapVisible(tester, find.text(tr('ai_voice_listen')));
    await tester.pump();
    expect(find.text(tr('ai_voice_no_voice')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a code that is not on the car goes with the app\'s own entry', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'P0301 or P0420?');
    await tester.pump();
    await tester.tap(find.byTooltip(tr('ai_send')));
    // Reading the bundled database is real I/O.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pump();
    final info = service.calls.single.single.codeInfo;
    expect(info.map((c) => c.code), ['P0420']);
    expect(info.single.description, contains('Catalyst'));
    await unmount(tester);
  });
}
