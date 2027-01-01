import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mycar/core/services/ai_mechanic_service.dart';

/// Answers every request with [status] and [body], and keeps the request.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body, {this.json = false});
  final bool json;
  final int status;
  final String body;
  RequestOptions? last;
  Object? sent;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    sent = options.data;
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [
          json ? Headers.jsonContentType : 'text/event-stream',
        ],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

String _sse(List<Map<String, Object>> events) =>
    events.map((e) => 'data: ${jsonEncode(e)}\n\n').join();

void main() {
  const vehicle = AiVehicle(vin: 'WBA6B2C55ED129731', make: 'BMW', year: '2014');
  const codes = [
    AiCode('P0301', description: 'Cylinder 1 misfire', freezeFrame: {'RPM': '850'}),
    AiCode('P0171', pending: true),
  ];
  const history = [AiTurn.user('Explain my codes')];

  (AiMechanicService, _Adapter) service(int status, String body) {
    final adapter = _Adapter(status, body);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = adapter;
    return (AiMechanicService(dio), adapter);
  }

  Stream<String> ask(AiMechanicService s) => s.reply(
    vehicle: vehicle,
    codes: codes,
    history: history,
    language: 'ar',
  );

  test('streams the text pieces in order and sends the whole context', () async {
    final (s, adapter) = service(
      200,
      _sse([
        {'type': 'text', 'text': 'Cylinder '},
        {'type': 'text', 'text': '1 misfires.'},
        {'type': 'done'},
      ]),
    );
    expect(await ask(s).toList(), ['Cylinder ', '1 misfires.']);

    expect(adapter.last!.path, '/ai-mechanic/chat');
    final body = adapter.sent! as Map;
    expect(body['language'], 'ar');
    expect(body['vehicle'], {
      'vin': 'WBA6B2C55ED129731',
      'make': 'BMW',
      'year': '2014',
    });
    expect((body['codes'] as List).first, {
      'code': 'P0301',
      'description': 'Cylinder 1 misfire',
      'pending': false,
      'freezeFrame': {'RPM': '850'},
    });
    expect(body['messages'], [
      {'role': 'user', 'content': 'Explain my codes'},
    ]);
  });

  test('a stream that ends without "done" was cut short', () async {
    final (s, _) = service(200, _sse([{'type': 'text', 'text': 'Cyl'}]));
    await expectLater(
      ask(s).toList(),
      throwsA(isA<AiMechanicException>().having(
        (e) => e.failure,
        'failure',
        AiFailure.cutShort,
      )),
    );
  });

  test('an error event part-way says why', () async {
    final (s, _) = service(
      200,
      _sse([
        {'type': 'text', 'text': 'Cyl'},
        {'type': 'error', 'code': 'refused'},
      ]),
    );
    await expectLater(
      ask(s).toList(),
      throwsA(isA<AiMechanicException>().having(
        (e) => e.failure,
        'failure',
        AiFailure.refused,
      )),
    );
  });

  for (final (status, failure) in [
    (503, AiFailure.notConfigured),
    (429, AiFailure.rateLimited),
    (401, AiFailure.signedOut),
    (422, AiFailure.refused),
    (502, AiFailure.unavailable),
  ]) {
    test('HTTP $status before any text is $failure', () async {
      final (s, _) = service(status, '{"code":"x"}');
      await expectLater(
        ask(s).toList(),
        throwsA(isA<AiMechanicException>().having(
          (e) => e.failure,
          'failure',
          failure,
        )),
      );
    });
  }

  test('a car with no VIN keeps only what is known', () {
    expect(const AiVehicle(make: 'Toyota').toJson(), {'make': 'Toyota'});
    expect(const AiVehicle().label, isNull);
    expect(vehicle.label, 'BMW 2014');
  });

  test('offline advice becomes context, and says how specific it is', () {
    final misfire = offlineAdviceFor('P0301');
    expect(misfire, isNotNull);
    expect(misfire, startsWith('Advice '));
    expect(misfire, contains('Likely causes:'));
    expect(offlineAdviceFor('not a code'), isNull);
  });

  group('AiPhoto', () {
    Uint8List bytes(List<int> head) =>
        Uint8List.fromList([...head, ...List.filled(32, 0)]);

    test('reads JPEG, PNG and WebP from their bytes', () {
      expect(AiPhoto.of(bytes([0xFF, 0xD8, 0xFF, 0xE0]))!.mediaType, 'image/jpeg');
      expect(AiPhoto.of(bytes([0x89, 0x50, 0x4E, 0x47]))!.mediaType, 'image/png');
      expect(
        AiPhoto.of(bytes([...ascii.encode('RIFF'), 1, 2, 3, 4, ...ascii.encode('WEBP')]))!
            .mediaType,
        'image/webp',
      );
    });

    test('refuses what the assistant cannot read, and oversized photos', () {
      // HEIC: ....ftypheic
      expect(AiPhoto.of(bytes([0, 0, 0, 24, ...ascii.encode('ftypheic')])), isNull);
      expect(
        AiPhoto.of(Uint8List(AiPhoto.maxBytes + 1)..setAll(0, [0xFF, 0xD8, 0xFF])),
        isNull,
      );
    });

    test('goes along with its question, as base64', () async {
      final (s, adapter) = service(200, _sse([{'type': 'done'}]));
      final photo = AiPhoto.of(bytes([0xFF, 0xD8, 0xFF, 0xE0]))!;
      await s
          .reply(
            vehicle: const AiVehicle(),
            codes: const [],
            history: [AiTurn.user('What is this light?', photo: photo)],
            language: 'en',
            scanned: false,
          )
          .toList();
      final msg = ((adapter.sent! as Map)['messages'] as List).single as Map;
      expect(msg['content'], 'What is this light?');
      expect(msg['image'], {
        'mediaType': 'image/jpeg',
        'data': base64Encode(photo.bytes),
      });
      expect((adapter.sent! as Map)['scanned'], false);
    });
  });

  group('a recorded question', () {
    test('is uploaded with the language and codes; the words come back', () async {
      final adapter = _Adapter(200, '{"text":" كود P0301 "}', json: true);
      final s = AiMechanicService(
        Dio(BaseOptions(baseUrl: 'https://api.test'))
          ..httpClientAdapter = adapter,
      );
      final text = await s.transcribe(
        Uint8List.fromList([1, 2, 3]),
        language: 'ar',
        codes: ['P0301', '480A12'],
      );
      expect(text, 'كود P0301');
      expect(adapter.last!.path, '/ai-mechanic/transcribe');
      final form = adapter.sent! as FormData;
      expect(Map.fromEntries(form.fields), {
        'language': 'ar',
        'codes': 'P0301,480A12',
      });
      final audio = form.files.single;
      expect(audio.key, 'audio');
      expect(audio.value.length, 3);
      expect(audio.value.contentType.toString(), 'audio/mp4');
    });

    for (final (status, failure) in [
      (503, AiFailure.notConfigured),
      (429, AiFailure.rateLimited),
      (401, AiFailure.signedOut),
      // A server from before voice was added.
      (404, AiFailure.unavailable),
    ]) {
      test('HTTP $status is $failure', () {
        final (s, _) = service(status, '{}');
        expect(
          s.transcribe(Uint8List(1), language: 'en'),
          throwsA(
            isA<AiMechanicException>().having((e) => e.failure, 'failure', failure),
          ),
        );
      });
    }
  });
}
