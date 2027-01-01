import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../app_services.dart';
import 'dtc_advice.dart';
import 'obd_service.dart';
import 'vin_decoder.dart';

/// The car the codes came from, as far as the app can tell.
@immutable
class AiVehicle {
  const AiVehicle({this.vin, this.make, this.model, this.year, this.country});

  /// From the VIN when the car reports one; otherwise the maker the driver
  /// chose (many GCC-market cars answer no VIN over OBD).
  factory AiVehicle.of(String? vin) {
    final decoded = vin == null ? const <String, String>{} : VinDecoder.decode(vin);
    String? known(String? v) =>
        v == null || v.isEmpty || v == VinDecoder.unknown ? null : v;
    final chosen = OBDService.instance.profileFor(vin)?.brands.first;
    return AiVehicle(
      vin: decoded.containsKey('error') ? null : vin,
      make: known(decoded['manufacturer']) ?? _title(chosen),
      year: known(decoded['year']),
      country: known(decoded['country']),
    );
  }

  final String? vin;
  final String? make;
  final String? model;
  final String? year;
  final String? country;

  /// "BMW 2014", "Toyota", or null when nothing is known.
  String? get label {
    final parts = [make, model, year].whereType<String>().toList();
    return parts.isEmpty ? null : parts.join(' ');
  }

  Map<String, Object> toJson() => {
    'vin': ?vin,
    'make': ?make,
    'model': ?model,
    'year': ?year,
    'country': ?country,
  };

  static String? _title(String? s) =>
      s == null || s.isEmpty ? null : s[0].toUpperCase() + s.substring(1);
}

/// One trouble code, with what the app already knows about it.
@immutable
class AiCode {
  const AiCode(
    this.code, {
    this.description,
    this.pending = false,
    this.module,
    this.freezeFrame = const {},
    this.clearedAt,
    this.advice,
  });

  final String code;
  final String? description;
  final bool pending;
  final String? module;
  final Map<String, String> freezeFrame;

  /// Set when the code came back after being cleared on this date: the
  /// fault is still there, not a one-off.
  final DateTime? clearedAt;

  /// The app's offline advice, in plain words, passed along so the answer
  /// builds on it instead of contradicting it.
  final String? advice;

  Map<String, Object> toJson() => {
    'code': code,
    if (description != null && description!.isNotEmpty)
      'description': _clip(description!, 300),
    'pending': pending,
    'module': ?module,
    if (freezeFrame.isNotEmpty) 'freezeFrame': freezeFrame,
    if (clearedAt != null) 'clearedAt': clearedAt!.toUtc().toIso8601String(),
    if (advice != null && advice!.isNotEmpty) 'advice': _clip(advice!, 1500),
  };
}

String _clip(String s, int max) => s.length <= max ? s : s.substring(0, max);

/// What the app read on the last scan, for the AI mechanic.
@immutable
class AiScan {
  const AiScan({required this.vehicle, required this.codes});

  final AiVehicle vehicle;

  /// Empty when the scan found nothing.
  final List<AiCode> codes;
}

/// The latest scan, kept for the AI mechanic bubble, which can be opened
/// from any screen. Null until the car has been scanned.
abstract final class AiScanStore {
  static final latest = ValueNotifier<AiScan?>(null);
}

/// Why the chat is open: the owner's own faults, or a car someone is
/// thinking of buying.
enum AiPurpose { diagnosis, prePurchase }

/// What a pre-purchase check found beyond the codes.
@immutable
class AiInspection {
  const AiInspection({
    this.findings = const [],
    this.distanceSinceClearKm,
    this.warmUpsSinceClear,
    this.minutesSinceClear,
    this.milDistanceKm,
    this.milOn,
    this.monitorsNotReady = const [],
    this.modulesNotRead = const [],
    this.batteryVolts,
  });

  /// The app's findings, in English, most serious first.
  final List<String> findings;
  final int? distanceSinceClearKm;
  final int? warmUpsSinceClear;
  final int? minutesSinceClear;
  final int? milDistanceKm;
  final bool? milOn;
  final List<String> monitorsNotReady;

  /// Modules that could not be read: unknown, not clean.
  final List<String> modulesNotRead;
  final double? batteryVolts;

  Map<String, Object> toJson() => {
    'findings': [for (final f in findings.take(20)) _clip(f, 300)],
    'distanceSinceClearKm': ?distanceSinceClearKm,
    'warmUpsSinceClear': ?warmUpsSinceClear,
    'minutesSinceClear': ?minutesSinceClear,
    'milDistanceKm': ?milDistanceKm,
    'milOn': ?milOn,
    if (monitorsNotReady.isNotEmpty)
      'monitorsNotReady': monitorsNotReady.take(15).toList(),
    if (modulesNotRead.isNotEmpty)
      'modulesNotRead': modulesNotRead.take(30).toList(),
    'batteryVolts': ?batteryVolts,
  };
}

/// A photo the user attached, e.g. of a warning light on the dashboard.
@immutable
class AiPhoto {
  const AiPhoto._(this.bytes, this.mediaType);

  /// The photo, if its bytes are a JPEG, PNG or WebP image the assistant
  /// can read; null for anything else (HEIC, a broken file).
  static AiPhoto? of(Uint8List bytes) {
    if (bytes.length > maxBytes) return null;
    final type = _typeOf(bytes);
    return type == null ? null : AiPhoto._(bytes, type);
  }

  /// The phone resizes before this (see the screen's picker); the server
  /// takes up to ~1.5 MB.
  static const maxBytes = 1500000;

  final Uint8List bytes;
  final String mediaType;

  static String? _typeOf(Uint8List b) {
    bool at(int i, List<int> sig) =>
        b.length >= i + sig.length &&
        [for (var k = 0; k < sig.length; k++) b[i + k]].join(',') ==
            sig.join(',');
    if (at(0, [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (at(0, [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
    if (at(0, ascii.encode('RIFF')) && at(8, ascii.encode('WEBP'))) {
      return 'image/webp';
    }
    return null;
  }

  Map<String, String> toJson() => {
    'mediaType': mediaType,
    'data': base64Encode(bytes),
  };
}

/// One message in the conversation.
@immutable
class AiTurn {
  const AiTurn.user(
    this.text, {
    this.photo,
    this.spoken = false,
    this.codeInfo = const [],
  }) : fromUser = true;
  const AiTurn.assistant(this.text)
    : fromUser = false,
      photo = null,
      spoken = false,
      codeInfo = const [];

  final bool fromUser;
  final String text;

  /// Only on the user's turns.
  final AiPhoto? photo;

  /// Asked by voice: the answer is short, and read aloud.
  final bool spoken;

  /// What the app knows about codes named in this message that are not
  /// among the car's own.
  final List<AiCodeInfo> codeInfo;

  Map<String, Object> toJson() => {
    'role': fromUser ? 'user' : 'assistant',
    'content': text,
    'image': ?photo?.toJson(),
    if (spoken) 'spoken': true,
    if (codeInfo.isNotEmpty)
      'codeInfo': [for (final c in codeInfo) c.toJson()],
  };
}

/// The app's own database entry for a code, so the assistant explains it
/// from there and not from memory.
@immutable
class AiCodeInfo {
  const AiCodeInfo(this.code, {this.description, this.advice});

  final String code;

  /// Null when the app has no entry for the code.
  final String? description;
  final String? advice;

  Map<String, Object> toJson() => {
    'code': code,
    if (description != null) 'description': _clip(description!, 400),
    if (advice != null) 'advice': _clip(advice!, 1500),
  };
}

enum AiFailure {
  /// The server has no AI key configured.
  notConfigured,

  /// Too many questions this hour.
  rateLimited,

  /// The model would not answer this.
  refused,

  /// The session expired: sign in again.
  signedOut,

  /// No connection to the server.
  offline,

  /// The answer stopped part-way.
  cutShort,

  /// Anything else.
  unavailable,
}

class AiMechanicException implements Exception {
  const AiMechanicException(this.failure);
  final AiFailure failure;

  @override
  String toString() => 'AiMechanicException($failure)';
}

/// Talks to the backend's AI mechanic: sends the car, its codes and the
/// conversation so far, and streams the reply back as it is written.
///
/// The model runs on the server, which holds the API key; the app only
/// ever talks to its own backend.
class AiMechanicService {
  AiMechanicService([Dio? dio]) : _dio = dio;

  final Dio? _dio;
  Dio get dio => _dio ?? AppServices.instance.apiClient.dio;

  /// The model may think for a while before the first word: allow for it.
  static const replyTimeout = Duration(seconds: 120);

  /// The longest a single message may be (the server rejects longer).
  static const maxMessageLength = 4000;

  /// The most turns one request may carry (the server rejects more).
  static const maxTurns = 40;

  /// Photos per conversation (each is sent again on every turn).
  static const maxPhotos = 4;

  /// Streams the reply to the last (user) turn of [history], piece by
  /// piece. Errors are [AiMechanicException]s.
  Stream<String> reply({
    required AiVehicle vehicle,
    required List<AiCode> codes,
    required List<AiTurn> history,
    required String language,
    bool scanned = true,
    AiPurpose purpose = AiPurpose.diagnosis,
    AiInspection? inspection,
  }) async* {
    final Response<ResponseBody> response;
    try {
      response = await dio.post<ResponseBody>(
        '/ai-mechanic/chat',
        data: {
          'vehicle': vehicle.toJson(),
          'codes': [for (final c in codes.take(60)) c.toJson()],
          'scanned': scanned,
          if (purpose == AiPurpose.prePurchase) 'purpose': 'pre_purchase',
          'inspection': ?inspection?.toJson(),
          'messages': [for (final t in history) t.toJson()],
          'language': language == 'ar' ? 'ar' : 'en',
        },
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: replyTimeout,
          headers: {'Accept': 'text/event-stream'},
        ),
      );
    } on DioException catch (e) {
      throw AiMechanicException(_failureFor(e));
    }

    var done = false;
    try {
      final lines = response.data!.stream
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final Object? event;
        try {
          event = jsonDecode(line.substring(5).trim());
        } on FormatException {
          continue;
        }
        if (event is! Map) continue;
        switch (event['type']) {
          case 'text':
            final text = event['text'];
            if (text is String) yield text;
          case 'done':
            done = true;
          case 'error':
            throw AiMechanicException(_failureForCode(event['code']));
        }
      }
    } on DioException catch (e) {
      throw AiMechanicException(_failureFor(e, midStream: true));
    }
    if (!done) throw const AiMechanicException(AiFailure.cutShort);
  }

  /// The longest recording sent (the screen stops there by itself).
  static const maxRecording = Duration(seconds: 60);

  /// The words in a recorded question, empty when nobody spoke. [codes]
  /// are the car's: the ones most likely to be said. Errors are
  /// [AiMechanicException]s.
  Future<String> transcribe(
    Uint8List recording, {
    required String language,
    List<String> codes = const [],
  }) async {
    try {
      final response = await dio.post<Map<String, dynamic>>(
        '/ai-mechanic/transcribe',
        data: FormData.fromMap({
          'language': language == 'ar' ? 'ar' : 'en',
          if (codes.isNotEmpty) 'codes': codes.take(12).join(','),
          'audio': MultipartFile.fromBytes(
            recording,
            filename: 'question.m4a',
            contentType: DioMediaType('audio', 'mp4'),
          ),
        }),
        options: Options(
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 40),
        ),
      );
      final text = response.data?['text'];
      return text is String ? text.trim() : '';
    } on DioException catch (e) {
      throw AiMechanicException(_failureFor(e));
    }
  }

  static AiFailure _failureFor(DioException e, {bool midStream = false}) {
    switch (e.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
        return midStream ? AiFailure.cutShort : AiFailure.offline;
      case DioExceptionType.receiveTimeout:
        return midStream ? AiFailure.cutShort : AiFailure.unavailable;
      default:
        break;
    }
    return switch (e.response?.statusCode) {
      401 => AiFailure.signedOut,
      429 => AiFailure.rateLimited,
      422 => AiFailure.refused,
      503 => AiFailure.notConfigured,
      _ => midStream ? AiFailure.cutShort : AiFailure.unavailable,
    };
  }

  static AiFailure _failureForCode(Object? code) => switch (code) {
    'not_configured' => AiFailure.notConfigured,
    'rate_limited' => AiFailure.rateLimited,
    'refused' => AiFailure.refused,
    _ => AiFailure.cutShort,
  };
}

/// The app's offline advice for [code], in English, as context for the
/// assistant: it then builds on what the app already shows the owner
/// instead of contradicting it. Null when there is none.
String? offlineAdviceFor(String code, {String? maker}) {
  final a = DtcAdvice.lookup(code, maker: maker);
  if (a == null) return null;
  final scope = switch (a.match) {
    DtcAdviceMatch.exact => 'specific to this code',
    DtcAdviceMatch.family => 'shared by this family of codes',
    DtcAdviceMatch.general => 'general for this system only',
  };
  return [
    'Advice $scope.',
    if (a.causes.isNotEmpty)
      'Likely causes: ${a.causes.map((c) => c.en).join('; ')}.',
    'Driving: ${a.urgency.name}. Who fixes: ${a.fixer.name}. '
        'Clearing: ${a.clearing.name}.',
    if (a.checks.isNotEmpty)
      'Owner checks: ${a.checks.map((c) => c.en).join('; ')}.',
    if (a.makerNote != null) 'Maker note: ${a.makerNote!.en}',
    if (a.note != null) 'Note: ${a.note!.en}',
  ].join(' ');
}
