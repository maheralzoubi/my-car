import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mycar/core/services/dtc_history_service.dart';

const _key = 'dtc_history_v1';
final svc = DtcHistoryService.instance;

Map<String, dynamic> _entryJson(DateTime at, double km, List<String> codes) =>
    DtcHistoryEntry(scannedAt: at, mileageKm: km, codes: codes).toJson();

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await svc.clearHistory(); // singleton: wipe in-memory state too
  });

  // ── Model ──────────────────────────────────────────────────────────────────

  group('DtcHistoryEntry', () {
    test('splits confirmed vs pending (Mode 07, "~" prefix) codes', () {
      final e = DtcHistoryEntry(
        scannedAt: DateTime(2026, 1, 1),
        mileageKm: 1000,
        codes: const ['P0420', '~P0171', 'C0035', '~U0100'],
      );
      expect(e.hasCodes, isTrue);
      expect(e.confirmedCount, 2);
      expect(e.pendingCount, 2);
    });

    test('a clean scan has no codes and zero counts', () {
      final e = DtcHistoryEntry(
          scannedAt: DateTime(2026, 1, 1), mileageKm: 0, codes: const []);
      expect(e.hasCodes, isFalse);
      expect(e.confirmedCount, 0);
      expect(e.pendingCount, 0);
    });

    test('JSON round-trip preserves timestamp, mileage and raw codes', () {
      final at = DateTime(2026, 3, 4, 5, 6, 7, 8);
      final e = DtcHistoryEntry(
          scannedAt: at, mileageKm: 123456.7, codes: const ['~P0300', 'B0001']);
      final back = DtcHistoryEntry.fromJson(
          jsonDecode(jsonEncode(e.toJson())) as Map<String, dynamic>);
      expect(back.scannedAt, at);
      expect(back.mileageKm, 123456.7);
      expect(back.codes, ['~P0300', 'B0001']);
    });

    test('fromJson accepts integer mileage', () {
      final e = DtcHistoryEntry.fromJson({
        'scannedAt': '2026-01-01T00:00:00.000',
        'mileageKm': 5000,
        'codes': <dynamic>[],
      });
      expect(e.mileageKm, 5000.0);
    });
  });

  // ── record ─────────────────────────────────────────────────────────────────

  group('record', () {
    test('adds an entry stamped with now, newest first', () async {
      final before = DateTime.now();
      await svc.record(codes: ['P0420'], mileageKm: 10000);
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await svc.record(codes: ['~P0171'], mileageKm: 10050);

      final list = svc.entries;
      expect(list, hasLength(2));
      expect(list.first.codes, ['~P0171']);
      expect(list.first.mileageKm, 10050);
      expect(list.last.codes, ['P0420']);
      expect(list.last.scannedAt.isBefore(before), isFalse);
      expect(list.first.scannedAt.isBefore(list.last.scannedAt), isFalse);
    });

    test('records clean scans (empty code list) too', () async {
      await svc.record(codes: [], mileageKm: 500);
      expect(svc.entries.single.hasCodes, isFalse);
    });

    test('persists to SharedPreferences as JSON', () async {
      await svc.record(codes: ['P0420', '~P0300'], mileageKm: 777.5);
      final prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(prefs.getString(_key)!) as List;
      expect(raw, hasLength(1));
      expect(raw.first['codes'], ['P0420', '~P0300']);
      expect(raw.first['mileageKm'], 777.5);
      expect(DateTime.tryParse(raw.first['scannedAt'] as String), isNotNull);
    });

    test('caps history at 50 entries, dropping the oldest', () async {
      for (var i = 0; i < 55; i++) {
        await svc.record(codes: ['P${(300 + i).toString().padLeft(4, '0')}'],
            mileageKm: i.toDouble());
      }
      expect(svc.entries, hasLength(50));
      expect(svc.entries.first.mileageKm, 54); // newest kept
      expect(svc.entries.last.mileageKm, 5); // entries 0–4 dropped

      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString(_key)!) as List, hasLength(50));
    });

    test('entries list is unmodifiable', () async {
      await svc.record(codes: ['P0420'], mileageKm: 1);
      expect(() => svc.entries.clear(), throwsUnsupportedError);
    });
  });

  // ── load ───────────────────────────────────────────────────────────────────

  group('load', () {
    test('restores persisted entries sorted newest first', () async {
      final older = DateTime(2025, 12, 1);
      final newer = DateTime(2026, 2, 1);
      SharedPreferences.setMockInitialValues({
        _key: jsonEncode([
          _entryJson(older, 1000, ['P0420']),
          _entryJson(newer, 2000, ['~P0171', 'U0100']),
        ]),
      });

      await svc.load();

      expect(svc.entries, hasLength(2));
      expect(svc.entries.first.scannedAt, newer);
      expect(svc.entries.first.pendingCount, 1);
      expect(svc.entries.first.confirmedCount, 1);
      expect(svc.entries.last.scannedAt, older);
    });

    test('record → restart → load round-trips', () async {
      await svc.record(codes: ['P0301', '~P0302'], mileageKm: 42);
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_key)!;

      // Simulate a cold start: fresh storage with the same bytes, empty memory.
      SharedPreferences.setMockInitialValues({_key: stored});
      await svc.load();

      expect(svc.entries.single.codes, ['P0301', '~P0302']);
      expect(svc.entries.single.mileageKm, 42);
    });

    test('nothing stored → no entries, no throw', () async {
      await svc.load();
      expect(svc.entries, isEmpty);
    });

    test('corrupt JSON is ignored without throwing', () async {
      SharedPreferences.setMockInitialValues({_key: '[{"scannedAt": 42'});
      await expectLater(svc.load(), completes);
      expect(svc.entries, isEmpty);
    });

    test('a structurally wrong entry is ignored without throwing', () async {
      SharedPreferences.setMockInitialValues({
        _key: jsonEncode([
          {'scannedAt': 'not-a-date', 'mileageKm': 1, 'codes': []},
        ]),
      });
      await expectLater(svc.load(), completes);
      expect(svc.entries, isEmpty);
    });

    test('one bad entry does not discard (or later overwrite) the rest',
        () async {
      final good = DateTime(2026, 2, 1);
      SharedPreferences.setMockInitialValues({
        _key: jsonEncode([
          {'scannedAt': 'not-a-date', 'mileageKm': 1, 'codes': []},
          _entryJson(good, 2000, ['P0420']),
          'not-an-object',
          {'scannedAt': '2026-01-01T00:00:00.000', 'codes': []}, // no mileage
        ]),
      });

      await svc.load();
      expect(svc.entries.single.scannedAt, good);

      // The next scan is appended to the surviving history on disk.
      await svc.record(codes: ['P0171'], mileageKm: 2100);
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString(_key)!) as List;
      expect(stored, hasLength(2));
      expect(stored.last['codes'], ['P0420']);
    });
  });

  // ── clearHistory ───────────────────────────────────────────────────────────

  group('clearHistory', () {
    test('empties memory and storage', () async {
      await svc.record(codes: ['P0420'], mileageKm: 1);
      await svc.clearHistory();

      expect(svc.entries, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(_key), isFalse);

      // And stays empty after a reload.
      await svc.load();
      expect(svc.entries, isEmpty);
    });
  });

  // ── Loading before writing ─────────────────────────────────────────────────

  group('record before any load', () {
    test('keeps the history already saved on disk', () async {
      // As at app start: something on disk, nothing loaded yet (the codes
      // screen records a scan without the history screen ever opening).
      SharedPreferences.setMockInitialValues({
        _key: jsonEncode([
          _entryJson(DateTime(2026, 1, 1), 1000, ['P0420']),
        ]),
      });
      svc.resetForTest();

      await svc.record(codes: ['P0171'], mileageKm: 1200);

      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString(_key)!) as List;
      expect(stored, hasLength(2));
      expect(stored.last['codes'], ['P0420']);
    });
  });

  // ── Cleared codes ──────────────────────────────────────────────────────────

  group('cleared codes', () {
    test('a code that was never cleared has no clearedAt', () async {
      expect(svc.clearedAt('P0420'), isNull);
    });

    test('remembers when each code was cleared, pending prefix ignored',
        () async {
      final before = DateTime.now();
      await svc.recordCleared(['P0420', '~P0171']);
      expect(svc.clearedAt('P0420'), isNotNull);
      expect(svc.clearedAt('P0420')!.isBefore(before), isFalse);
      expect(svc.clearedAt('P0171'), isNotNull);
      expect(svc.clearedAt('~P0171'), isNotNull);
      expect(svc.clearedAt('p0420'), isNotNull);
      expect(svc.clearedAt('P0300'), isNull);
    });

    test('survives an app restart', () async {
      await svc.recordCleared(['B0001']);
      final at = svc.clearedAt('B0001');
      svc.resetForTest();
      expect(svc.clearedAt('B0001'), isNull); // memory is gone…
      await svc.ensureLoaded();
      expect(svc.clearedAt('B0001'), at); // …disk still has it
    });

    test('a later clear moves the time forward', () async {
      await svc.recordCleared(['P0420']);
      final first = svc.clearedAt('P0420')!;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await svc.recordCleared(['P0420']);
      expect(svc.clearedAt('P0420')!.isAfter(first), isTrue);
    });

    test('keeps the 100 most recent codes', () async {
      for (var i = 0; i < 105; i++) {
        await svc.recordCleared(['P${(0x100 + i).toRadixString(16)}']);
      }
      final prefs = await SharedPreferences.getInstance();
      final stored =
          jsonDecode(prefs.getString('dtc_cleared_v1')!) as Map<String, dynamic>;
      expect(stored, hasLength(100));
      expect(svc.clearedAt('P100'), isNull); // the oldest went first
      expect(svc.clearedAt('P168'), isNotNull);
    });

    test('unreadable stored data is ignored, not fatal', () async {
      SharedPreferences.setMockInitialValues({
        'dtc_cleared_v1': '{"P0420": "not a date", "P0171": 5',
      });
      svc.resetForTest();
      await svc.ensureLoaded();
      expect(svc.clearedAt('P0420'), isNull);
    });

    test('clearHistory forgets cleared codes too', () async {
      await svc.recordCleared(['P0420']);
      await svc.clearHistory();
      expect(svc.clearedAt('P0420'), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('dtc_cleared_v1'), isFalse);
    });
  });
}
