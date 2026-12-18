import 'package:flutter_test/flutter_test.dart';
import 'package:mycar/core/services/bmw_cbs.dart';

/// Builds a `22 1001` payload: a record count, then [items].length records
/// of [recordLength] bytes, each led by its item code and filled with
/// arbitrary values.
///
/// The filler is deliberately varied rather than zeros: the parser must
/// key off the leading item code and the arithmetic, not off anything in
/// the body, and padding would hide a parser that accidentally relied on
/// it.
List<int> payload(List<int> items, {required int recordLength}) => [
  items.length,
  for (final (i, code) in items.indexed) ...[
    code,
    for (var b = 1; b < recordLength; b++) (i * 17 + b * 5) & 0xFF,
  ],
];

void main() {
  group('CbsRecords.parse', () {
    test('derives the record length from the answer rather than assuming '
        'one', () {
      // The same five items at three different record lengths: nothing
      // here tells the parser which, so it has to work it out.
      for (final length in [8, 12, 16]) {
        final cbs = CbsRecords.parse(
          payload(const [0x01, 0x02, 0x03, 0x20, 0x21], recordLength: length),
        );
        expect(cbs, isNotNull, reason: 'length $length');
        expect(cbs!.recordLength, length);
        expect(cbs.records, hasLength(5));
        expect(cbs.records.every((r) => r.length == length), isTrue);
      }
    });

    test('names each item from BMW\'s own table, in the order reported', () {
      final cbs = CbsRecords.parse(
        payload(const [0x01, 0x06, 0x03, 0x21], recordLength: 12),
      )!;
      expect(cbs.items.map((i) => i.name), [
        'engine oil',
        'rear brake pads',
        'brake fluid',
        'emissions test',
      ]);
      expect(cbs.items.map((i) => i.code), [0x01, 0x06, 0x03, 0x21]);
    });

    test('a car that tracks nothing is empty, not a failure', () {
      final cbs = CbsRecords.parse(const [0x00]);
      expect(cbs, isNotNull);
      expect(cbs!.items, isEmpty);
      expect(cbs.records, isEmpty);
    });

    test('an answer whose length is not a whole number of records is '
        'rejected', () {
      // Says four records; the body divides into four unevenly.
      expect(CbsRecords.parse([0x04, ...List.filled(45, 0x01)]), isNull);
    });

    test('a record not led by a documented item code is rejected', () {
      final bytes = payload(const [0x01, 0x02], recordLength: 12);
      bytes[1 + 12] = 0x77; // not in BMW's CBSKENNUNG table
      expect(CbsRecords.parse(bytes), isNull);
    });

    test('a misframed answer is caught by the leading codes, not accepted '
        'as a shorter record', () {
      // Three 12-byte records, but the count byte claims four. The body
      // then divides evenly into 9-byte records, so the arithmetic alone
      // would be satisfied — only the item codes catch it.
      final real = payload(const [0x01, 0x02, 0x03], recordLength: 12);
      final misframed = [0x04, ...real.sublist(1)];
      expect(misframed.sublist(1).length % 4, 0, reason: 'premise');
      expect(CbsRecords.parse(misframed), isNull);
    });

    test('an implausible record length is rejected even when it divides', () {
      // 40 records of 1 byte each: the arithmetic works, the framing does
      // not, and every leading byte would have to be an item code.
      expect(CbsRecords.parse([40, ...List.filled(40, 0x01)]), isNull);
    });

    test('nothing, or a truncated answer, is null', () {
      expect(CbsRecords.parse(null), isNull);
      expect(CbsRecords.parse(const []), isNull);
      expect(CbsRecords.parse(const [0x05]), isNull);
    });

    test('the record bytes are kept whole, for the field decoding that '
        'still needs a layout from a real car', () {
      final cbs = CbsRecords.parse(
        payload(const [0x01], recordLength: 12),
      )!;
      expect(cbs.records.single, hasLength(12));
      expect(cbs.records.single.first, 0x01);
    });
  });
}
