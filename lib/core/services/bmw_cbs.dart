import 'obd_modules.dart' show bmwCbsItems;

/// BMW Condition Based Service data, as far as it can be read without
/// guessing.
///
/// The car answers `22 1001` with a record count followed by that many
/// records, one per service item — engine oil, brake pads, brake fluid,
/// the statutory inspection and so on. BMW's own description names every
/// field inside a record (remaining distance, its unit, availability,
/// service counter, target month and year, forecast interval, status) but
/// **never states their order**, and no description file anywhere carries
/// a layout table for this identifier.
///
/// So this decodes exactly as far as the evidence allows and no further:
/// how many records there are, how long each one is, and which service
/// item each belongs to. Those three are *derived* from the answer and
/// then checked, rather than assumed — the record length comes out of the
/// arithmetic, and every record has to begin with an item code BMW
/// documents. The numbers inside a record wait for a layout read off a
/// real car, because a guessed one would show an owner a wrong service
/// interval, and a wrong interval is worse than none.
class CbsRecords {
  const CbsRecords({
    required this.recordLength,
    required this.items,
    required this.records,
  });

  /// Bytes per record, derived from the answer's own length.
  final int recordLength;

  /// The service items this car tracks, in the order it reported them.
  final List<CbsItem> items;

  /// Each record's bytes, for the field decoding that is still to come.
  final List<List<int>> records;

  /// Plausible record lengths. CBS4 is documented as 12 bytes; CBS5's
  /// length is not stated anywhere, so the range stays wide enough to
  /// accept it and narrow enough that a misframed answer fails instead of
  /// producing nonsense.
  static const _minRecord = 6;
  static const _maxRecord = 24;

  /// The records in [bytes], the data of a `22 1001` answer (everything
  /// after the `62 10 01` header), or null when it cannot be read as
  /// records at all.
  ///
  /// Null rather than a partial answer is the point: every check here
  /// exists so that a layout we have not confirmed fails loudly instead
  /// of being displayed as a service interval.
  static CbsRecords? parse(List<int>? bytes) {
    if (bytes == null || bytes.isEmpty) return null;
    final count = bytes.first;
    // A count of zero is a complete answer on its own: the car tracks no
    // service items, and there is nothing after the count byte to read.
    if (count == 0) {
      return const CbsRecords(recordLength: 0, items: [], records: []);
    }
    if (bytes.length < 2) return null;
    final body = bytes.sublist(1);
    if (body.length % count != 0) return null;
    final length = body.length ~/ count;
    if (length < _minRecord || length > _maxRecord) return null;

    final records = <List<int>>[];
    final items = <CbsItem>[];
    for (var i = 0; i < count; i++) {
      final record = body.sublist(i * length, (i + 1) * length);
      final name = bmwCbsItems[record.first];
      // Every record has to start with an item code BMW documents. This
      // is what turns a guess about the framing into a check: a wrong
      // record length shifts the leading byte of all but the first
      // record, and the odds of the shifted bytes all landing on the
      // twelve valid codes are small.
      if (name == null) return null;
      records.add(record);
      items.add(CbsItem(code: record.first, name: name));
    }
    return CbsRecords(
      recordLength: length,
      items: items,
      records: records,
    );
  }
}

/// One service item the car tracks.
class CbsItem {
  const CbsItem({required this.code, required this.name});

  /// BMW's own identifier for it (`CBSKENNUNG`).
  final int code;

  /// What it is, in English, from BMW's table.
  final String name;

  @override
  String toString() =>
      '0x${code.toRadixString(16).toUpperCase().padLeft(2, '0')} $name';
}
