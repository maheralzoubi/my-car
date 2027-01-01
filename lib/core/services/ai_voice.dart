import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:record/record.dart';

/// Records a spoken question.
class AiVoiceRecorder {
  AudioRecorder? _recorder;

  /// Asks for the microphone if needed, then starts. False when the owner
  /// did not allow it.
  Future<bool> start() async {
    final recorder = _recorder ??= AudioRecorder();
    if (!await recorder.hasPermission()) return false;
    final name = 'ai_question_${DateTime.now().microsecondsSinceEpoch}.m4a';
    // Speech recognition works at 16 kHz mono: a minute is ~250 KB.
    await recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        sampleRate: 16000,
        numChannels: 1,
        bitRate: 32000,
        noiseSuppress: true,
      ),
      path: '${Directory.systemTemp.path}/$name',
    );
    return true;
  }

  /// Ends the recording and returns it; the file does not stay on the
  /// phone. Null when nothing was recorded.
  Future<Uint8List?> stop() async {
    final path = await _recorder?.stop();
    if (path == null) return null;
    final file = File(path);
    try {
      return await file.exists() ? await file.readAsBytes() : null;
    } finally {
      await file.delete().then((_) {}, onError: (_) {});
    }
  }

  /// Ends the recording and throws it away.
  Future<void> cancel() async => _recorder?.cancel();

  Future<void> dispose() async {
    await _recorder?.dispose();
    _recorder = null;
  }
}

/// Reads answers aloud with the phone's own voices: free, and offline.
class AiSpeaker {
  FlutterTts? _tts;

  Future<FlutterTts> _ready() async {
    if (_tts case final tts?) return tts;
    final tts = _tts = FlutterTts();
    // [speak] ends when the voice does, not when it starts.
    await tts.awaitSpeakCompletion(true);
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await tts.setSharedInstance(true);
    }
    return tts;
  }

  /// Reads [text]; ends when it is finished or stopped. False when the
  /// phone has no voice for the language.
  Future<bool> speak(String text) async {
    final tts = await _ready();
    final language = await _voiceFor(tts, text);
    if (language == null) return false;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // Recording leaves the session set for the microphone; this is heard
      // with the ring switch on silent, and lowers music meanwhile.
      await tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [
        IosTextToSpeechAudioCategoryOptions.duckOthers,
      ], IosTextToSpeechAudioMode.spokenAudio);
    }
    await tts.setLanguage(language);
    await tts.speak(speakable(text));
    return true;
  }

  Future<void> stop() async => _tts?.stop();

  static Future<String?> _voiceFor(FlutterTts tts, String text) async {
    final wanted = _arabicLetters.hasMatch(text)
        ? const ['ar-SA', 'ar-001', 'ar']
        : const ['en-US', 'en-GB', 'en'];
    for (final language in wanted) {
      if (await tts.isLanguageAvailable(language) == true) return language;
    }
    return null;
  }

  static final _arabicLetters = RegExp(r'[\u0621-\u064A]');
  static final _codes = RegExp(r'\b([PCBU])([0-3][0-9A-F]{3})\b');

  /// [text] as it should be said: codes letter by letter ("P 0 3 0 1", not
  /// "P three hundred and one"), and no list or Markdown marks.
  @visibleForTesting
  static String speakable(String text) => text
      .replaceAllMapped(_codes, (m) => '${m[1]}${m[2]}'.split('').join(' '))
      .replaceAll(RegExp(r'[*#_`•]+'), ' ')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .trim();
}
