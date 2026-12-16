import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:profitnet/features/onboarding/domain/display_name_validator.dart';
import 'package:profitnet/features/onboarding/domain/phone_number_normalizer.dart';

/// The validation rules are shared with the server and the other clients
/// through `api/test-vectors` (X-11). The vectors are read in place, never
/// copied, so every platform checks the same cases. `flutter test` runs
/// from the package root, i.e. `flutter/`.
List<({String input, String? normalized})> _cases(String file) {
  final File source = File('../api/test-vectors/$file');
  final Map<String, Object?> json =
      jsonDecode(source.readAsStringSync()) as Map<String, Object?>;
  return <({String input, String? normalized})>[
    for (final Map<String, Object?> entry
        in (json['cases']! as List<Object?>).cast<Map<String, Object?>>())
      (
        input: entry['input']! as String,
        normalized: entry['normalized'] as String?,
      ),
  ];
}

String _describe(String input) => input.runes
    .map((int r) => 'U+${r.toRadixString(16).toUpperCase().padLeft(4, '0')}')
    .join(' ');

void main() {
  test('display_name.json', () {
    final List<({String input, String? normalized})> cases = _cases(
      'display_name.json',
    );
    expect(cases, isNotEmpty);
    for (final (:String input, :String? normalized) in cases) {
      expect(
        DisplayNameValidator.normalize(input),
        normalized,
        reason: _describe(input),
      );
    }
  });

  test('phone_number.json', () {
    final List<({String input, String? normalized})> cases = _cases(
      'phone_number.json',
    );
    expect(cases, isNotEmpty);
    for (final (:String input, :String? normalized) in cases) {
      expect(
        PhoneNumberNormalizer.normalize(input),
        normalized,
        reason: _describe(input),
      );
    }
  });
}
