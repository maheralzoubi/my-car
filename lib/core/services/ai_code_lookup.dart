import 'ai_mechanic_service.dart';
import 'dtc_repository.dart';

/// Finds trouble codes in what the owner typed or said, and looks them up
/// in the app's own database.
abstract final class AiCodeLookup {
  /// The most codes looked up for one message (the server takes no more).
  static const maxCodes = 5;

  static const _latin = '0123456789';
  static const _arabic = '٠١٢٣٤٥٦٧٨٩';

  // "P0301", "p 0301", "P-0301", "P 0 3 0 1". Only P may stand apart from
  // its digits: "a Mercedes C 2014" is a car, not a code.
  static final _code = RegExp(
    r'(?<![A-Za-z0-9])(P[ \-]?|[CBU])([0-3])[ \-]?([0-9A-F])[ \-]?([0-9A-F])[ \-]?([0-9A-F])(?![A-Za-z0-9])',
    caseSensitive: false,
  );

  // A code said without its letter: "كود 0301", "code 0301".
  static final _bare = RegExp(
    r'((?:كود|الكود|رمز|الرمز|code)\s+(?:رقم\s+|number\s+)?)([0-3][0-9A-F]{3})(?![A-Za-z0-9])',
    caseSensitive: false,
  );

  static String _westernDigits(String s) => s.replaceAllMapped(
    RegExp('[$_arabic]'),
    (m) => _latin[_arabic.indexOf(m[0]!)],
  );

  static String _join(Match m) =>
      [m[1]![0], for (var i = 2; i <= 5; i++) m[i]!].join().toUpperCase();

  /// [heard] with its codes written properly. Speech recognition spaces
  /// codes out and, in Arabic, often drops the letter; the letter comes
  /// back only when exactly one of the car's codes ([known]) ends that way.
  static String tidy(String heard, Iterable<String> known) {
    final spelled = _westernDigits(heard).replaceAllMapped(_code, _join);
    return spelled.replaceAllMapped(_bare, (m) {
      final digits = m[2]!.toUpperCase();
      final matches = {
        for (final k in known)
          if (k.length >= 5 && k.toUpperCase().substring(1, 5) == digits)
            k.toUpperCase().substring(0, 5),
      }.where((k) => 'PCBU'.contains(k[0]));
      return matches.length == 1 ? '${m[1]}${matches.single}' : m[0]!;
    });
  }

  /// The codes named in [text], in order, without repeats.
  static List<String> codesIn(String text) => {
    for (final m in _code.allMatches(_westernDigits(text))) _join(m),
  }.toList();

  /// What the app knows about each of [codes], for the assistant.
  static Future<List<AiCodeInfo>> describe(
    List<String> codes, {
    required String language,
    String? maker,
  }) async {
    final repository = DtcRepository();
    return [
      for (final code in codes.take(maxCodes))
        AiCodeInfo(
          code,
          description: await repository.bundledDescription(
            code,
            languageCode: language,
          ),
          advice: offlineAdviceFor(code, maker: maker),
        ),
    ];
  }
}
