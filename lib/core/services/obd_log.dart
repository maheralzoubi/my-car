import 'dart:collection';

/// What an [OBDLogEntry] records.
enum OBDLogKind {
  /// Command written to the adapter.
  tx,

  /// Raw '>'-terminated reply from the adapter.
  rx,

  /// Connection lifecycle / informational note.
  event,

  /// Timeout, write failure, failed connect, link drop.
  error,
}

class OBDLogEntry {
  const OBDLogEntry(this.time, this.kind, this.text);

  final DateTime time;
  final OBDLogKind kind;
  final String text;

  static const _tags = {
    OBDLogKind.tx: 'TX ',
    OBDLogKind.rx: 'RX ',
    OBDLogKind.event: '-- ',
    OBDLogKind.error: '!! ',
  };

  @override
  String toString() {
    String two(int n) => n.toString().padLeft(2, '0');
    final t = '${two(time.hour)}:${two(time.minute)}:${two(time.second)}.'
        '${time.millisecond.toString().padLeft(3, '0')}';
    return '$t ${_tags[kind]}$text';
  }
}

/// Ring buffer of raw ELM327 traffic (commands, raw replies, timings,
/// errors) so a failure on a real car can be copied from the connection
/// screen and diagnosed later. Oldest entries are dropped past [capacity].
class OBDLog {
  OBDLog({this.capacity = 800});

  /// Shared log written by the production adapter.
  static final OBDLog instance = OBDLog();

  final int capacity;
  final _entries = ListQueue<OBDLogEntry>();

  List<OBDLogEntry> get entries => List.unmodifiable(_entries);

  void tx(String command) => _add(OBDLogKind.tx, escape(command));

  /// [raw] reply (control characters made visible) and how long it took.
  void rx(String raw, {Duration? took}) => _add(
        OBDLogKind.rx,
        took == null ? escape(raw) : '${escape(raw)}  (${took.inMilliseconds} ms)',
      );

  void event(String message) => _add(OBDLogKind.event, message);

  void error(String message) => _add(OBDLogKind.error, message);

  void clear() {
    _entries.clear();
    _pinned.clear();
    _capture = null;
  }

  // ── Pinned sections ───────────────────────────────────────────────────────
  // Live polling fills the ring buffer within a minute, so one-off exchanges
  // worth diagnosing later (a module scan) are kept apart, by title; a new
  // section with the same title replaces the old one.

  final _pinned = <String, List<String>>{};
  List<OBDLogEntry>? _capture;

  Map<String, List<String>> get pinned => Map.unmodifiable(_pinned);

  void pin(String title, List<String> lines) => _pinned[title] = lines;

  /// Starts collecting every entry logged from now on, for [pinCapture].
  void startCapture() => _capture = [];

  /// Ends the capture and pins what it collected under [title].
  void pinCapture(String title) {
    final captured = _capture;
    _capture = null;
    if (captured != null) pin(title, [for (final e in captured) '$e']);
  }

  /// Plain-text dump, oldest first, optionally preceded by [header] lines.
  String dump({List<String> header = const []}) {
    final b = StringBuffer();
    for (final h in header) {
      b.writeln(h);
    }
    if (header.isNotEmpty) b.writeln();
    _pinned.forEach((title, lines) {
      b.writeln('== $title ==');
      lines.forEach(b.writeln);
      b.writeln();
    });
    if (_entries.isEmpty) b.writeln('(no adapter traffic recorded)');
    for (final e in _entries) {
      b.writeln(e);
    }
    return b.toString();
  }

  void _add(OBDLogKind kind, String text) {
    final entry = OBDLogEntry(DateTime.now(), kind, text);
    _capture?.add(entry);
    _entries.addLast(entry);
    while (_entries.length > capacity) {
      _entries.removeFirst();
    }
  }

  /// [s] with CR / LF / other control characters spelled out, so the exact
  /// bytes the adapter sent survive copy-paste.
  static String escape(String s) {
    final b = StringBuffer();
    for (final c in s.codeUnits) {
      if (c == 0x0D) {
        b.write(r'\r');
      } else if (c == 0x0A) {
        b.write(r'\n');
      } else if (c < 0x20 || c == 0x7F) {
        b.write('\\x${c.toRadixString(16).padLeft(2, '0')}');
      } else {
        b.writeCharCode(c);
      }
    }
    return b.toString();
  }
}
