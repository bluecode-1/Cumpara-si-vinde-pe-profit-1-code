/// The characters with the Unicode `White_Space` property, which is what
/// the onboarding rules (spec section 3) mean by "Unicode whitespace".
///
/// Spelled out instead of relying on `String.trim()` or `\s`, which also
/// treat U+FEFF (byte order mark) as whitespace, so that all three clients
/// follow the same list.
abstract final class UnicodeWhitespace {
  static const Set<int> codePoints = <int>{
    0x0009, 0x000A, 0x000B, 0x000C, 0x000D, 0x0020, 0x0085, 0x00A0, //
    0x1680, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, //
    0x2007, 0x2008, 0x2009, 0x200A, 0x2028, 0x2029, 0x202F, 0x205F, //
    0x3000,
  };

  static bool isWhitespace(int codePoint) => codePoints.contains(codePoint);

  /// [input] without leading and trailing whitespace.
  static String trim(String input) {
    final List<int> runes = input.runes.toList();
    int start = 0;
    int end = runes.length;
    while (start < end && isWhitespace(runes[start])) {
      start++;
    }
    while (end > start && isWhitespace(runes[end - 1])) {
      end--;
    }
    return String.fromCharCodes(runes, start, end);
  }

  /// [input] with every whitespace character removed.
  static String removeAll(String input) => String.fromCharCodes(
    input.runes.where((int codePoint) => !isWhitespace(codePoint)),
  );
}
