import 'package:profitnet/features/onboarding/domain/unicode_whitespace.dart';

/// Validates Romanian mobile numbers and converts them to E.164.
///
/// Accepted inputs (spec section 3): `07XXXXXXXX`, `7XXXXXXXX` and
/// `+407XXXXXXXX`, with any Unicode whitespace anywhere; digits must be
/// ASCII. Anything else is rejected without calling the server.
abstract final class PhoneNumberNormalizer {
  /// The fixed country prefix shown in front of the input field.
  static const String countryPrefix = '+40';

  static final RegExp _accepted = RegExp(r'^(?:\+40|0)?(7[0-9]{8})$');

  /// Returns the number as `+407XXXXXXXX`, or `null` when [input] is not a
  /// valid Romanian mobile number.
  static String? normalize(String input) {
    final RegExpMatch? match = _accepted.firstMatch(
      UnicodeWhitespace.removeAll(input),
    );
    return match == null ? null : '$countryPrefix${match.group(1)}';
  }

  /// The national form (`07XXXXXXXX`) of an E.164 number produced by
  /// [normalize], for showing it in the input field again.
  static String toNational(String e164) => e164.startsWith(countryPrefix)
      ? '0${e164.substring(countryPrefix.length)}'
      : e164;
}
