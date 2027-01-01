import 'dart:convert';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

// ── Model ──────────────────────────────────────────────────────────────────────

class DtcHistoryEntry {
  final DateTime scannedAt;
  final double mileageKm;
  final List<String> codes; // raw codes including '~' pending prefix

  const DtcHistoryEntry({
    required this.scannedAt,
    required this.mileageKm,
    required this.codes,
  });

  bool get hasCodes => codes.isNotEmpty;
  int get confirmedCount => codes.where((c) => !c.startsWith('~')).length;
  int get pendingCount   => codes.where((c) =>  c.startsWith('~')).length;

  Map<String, dynamic> toJson() => {
        'scannedAt':  scannedAt.toIso8601String(),
        'mileageKm':  mileageKm,
        'codes':      codes,
      };

  factory DtcHistoryEntry.fromJson(Map<String, dynamic> j) => DtcHistoryEntry(
        scannedAt:  DateTime.parse(j['scannedAt'] as String),
        mileageKm:  (j['mileageKm'] as num).toDouble(),
        codes:      List<String>.from(j['codes'] as List),
      );
}

// ── Service ────────────────────────────────────────────────────────────────────

class DtcHistoryService {
  DtcHistoryService._();
  static final DtcHistoryService instance = DtcHistoryService._();

  static const _prefKey  = 'dtc_history_v1';
  static const _clearedKey = 'dtc_cleared_v1';
  static const _maxEntries = 50;
  static const _maxCleared = 100;

  List<DtcHistoryEntry> _entries = [];
  List<DtcHistoryEntry> get entries => List.unmodifiable(_entries);

  /// When each code was last cleared, by bare code (no '~').
  Map<String, DateTime> _cleared = {};

  /// Whether memory reflects what is on disk. [record] and [recordCleared]
  /// load first: writing before a load would replace the saved history
  /// with whatever this session happened to hold.
  bool _loaded = false;

  /// Forgets everything in memory, as at app start (disk is untouched).
  @visibleForTesting
  void resetForTest() {
    _entries = [];
    _cleared = {};
    _loaded = false;
  }

  /// Loads from disk once per app run; later calls do nothing.
  Future<void> ensureLoaded() async {
    if (!_loaded) await load();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _cleared = _readCleared(prefs.getString(_clearedKey));
    _loaded = true;
    final raw = prefs.getString(_prefKey);
    if (raw == null) return;
    try {
      final list = jsonDecode(raw) as List;
      // Skip unreadable entries one by one: dropping the whole list here
      // would let the next record() overwrite every good entry on disk.
      final parsed = <DtcHistoryEntry>[];
      for (final e in list) {
        try {
          parsed.add(DtcHistoryEntry.fromJson(e as Map<String, dynamic>));
        } catch (_) {}
      }
      _entries = parsed..sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    } catch (_) {}
  }

  /// Record a completed scan. Call this from the diagnostic screen after fetching DTCs.
  Future<void> record({
    required List<String> codes,
    required double mileageKm,
  }) async {
    await ensureLoaded();
    final entry = DtcHistoryEntry(
      scannedAt: DateTime.now(),
      mileageKm: mileageKm,
      codes: codes,
    );
    _entries.insert(0, entry);
    if (_entries.length > _maxEntries) _entries = _entries.take(_maxEntries).toList();
    await _save();
  }

  Future<void> clearHistory() async {
    _entries = [];
    _cleared = {};
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefKey);
    await prefs.remove(_clearedKey);
  }

  // ── Cleared codes ──────────────────────────────────────────────────────────

  static String _bare(String code) {
    final c = code.trim().toUpperCase();
    return c.startsWith('~') ? c.substring(1) : c;
  }

  /// Notes that [codes] were just cleared, so a later scan that finds one
  /// again can say the fault came back — the surest sign its cause is
  /// still there. Call it only after the car confirmed the clear.
  Future<void> recordCleared(Iterable<String> codes) async {
    await ensureLoaded();
    final now = DateTime.now();
    for (final c in codes) {
      final bare = _bare(c);
      if (bare.isNotEmpty) _cleared[bare] = now;
    }
    if (_cleared.length > _maxCleared) {
      final newest = _cleared.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      _cleared = Map.fromEntries(newest.take(_maxCleared));
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _clearedKey,
      jsonEncode(_cleared.map((k, v) => MapEntry(k, v.toIso8601String()))),
    );
  }

  /// When [code] (pending '~' ignored) was last cleared, or null if it
  /// never was. A code that is stored again now *came back* after that.
  /// Reflects disk only after [ensureLoaded].
  DateTime? clearedAt(String code) => _cleared[_bare(code)];

  static Map<String, DateTime> _readCleared(String? raw) {
    if (raw == null) return {};
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final out = <String, DateTime>{};
      map.forEach((k, v) {
        final at = v is String ? DateTime.tryParse(v) : null;
        if (at != null) out[k] = at;
      });
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, jsonEncode(_entries.map((e) => e.toJson()).toList()));
  }
}
