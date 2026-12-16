import 'package:profitnet/features/onboarding/domain/unicode_whitespace.dart';

/// Rules for the public display name (spec section 3): leading and trailing
/// Unicode whitespace (NBSP included) is removed, then the length must be
/// 2 to 40 Unicode code points. No normalisation is applied.
abstract final class DisplayNameValidator {
  static const int minLength = 2;
  static const int maxLength = 40;

  /// Returns the trimmed name, or `null` when its length is out of range.
  /// Length is counted in code points, so "Ștefan" counts 6 and an emoji
  /// built from several code points counts each of them.
  static String? normalize(String input) {
    final String name = UnicodeWhitespace.trim(input);
    final int length = name.runes.length;
    return length >= minLength && length <= maxLength ? name : null;
  }
}
