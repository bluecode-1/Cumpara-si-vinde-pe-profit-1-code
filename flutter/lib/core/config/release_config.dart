import 'dart:convert';

/// Build-time configuration rules shared by `bootstrap()` and
/// `tool/check_release_config.dart` (spec 7.9). Pure Dart on purpose: the
/// tool runs on the Dart VM, without Flutter.

/// Names of the `--dart-define` values the app reads.
abstract final class BuildDefines {
  static const String apiBaseUrl = 'API_BASE_URL';
  static const String certificatePins = 'CERTIFICATE_PINS';
  static const String allowUnpinnedRelease = 'ALLOW_UNPINNED_RELEASE';
  static const String fakeApi = 'FAKE_API';
  static const String termsUrl = 'LEGAL_TERMS_URL';
  static const String privacyUrl = 'LEGAL_PRIVACY_URL';
  static const String policyVersion = 'POLICY_VERSION';
}

/// Defaults used when a define is absent.
abstract final class BuildDefaults {
  static const String apiBaseUrl = 'https://api.staging.profitnet.example/v1';
  static const String termsUrl = 'https://profitnet.example/legal/terms';
  static const String privacyUrl = 'https://profitnet.example/legal/privacy';
  static const String policyVersion = '2026-11';
}

/// A release build needs at least a primary and a backup pin.
const int minimumReleasePins = 2;

const String _pinPrefix = 'sha256/';

/// Splits the comma-separated `CERTIFICATE_PINS` value into pins of the
/// shared format `sha256/<base64 of SHA-256 over the DER SubjectPublicKeyInfo>`
/// (the format OkHttp uses). Blank entries are ignored.
///
/// Throws a [FormatException] naming the first malformed entry.
Set<String> parseCertificatePins(String raw) {
  final Set<String> pins = <String>{};
  for (final String entry in raw.split(',')) {
    final String pin = entry.trim();
    if (pin.isEmpty) {
      continue;
    }
    if (!isValidCertificatePin(pin)) {
      throw FormatException(
        'Certificate pin must look like sha256/<base64 SHA-256 of the '
        'SubjectPublicKeyInfo>',
        pin,
      );
    }
    pins.add(pin);
  }
  return pins;
}

/// Whether [pin] is `sha256/` followed by the standard base64 encoding of
/// exactly 32 bytes.
bool isValidCertificatePin(String pin) {
  if (!pin.startsWith(_pinPrefix)) {
    return false;
  }
  try {
    return base64.decode(pin.substring(_pinPrefix.length)).length == 32;
  } on FormatException {
    return false;
  }
}

/// Everything that makes the given configuration unfit for a release build;
/// empty when it is acceptable.
///
///  * the API URL must be an absolute `https` URL - always;
///  * the host must not be a `.example` placeholder and at least
///    [minimumReleasePins] distinct pins must be configured - unless
///    [allowUnpinnedRelease], which exists only so that CI can verify that a
///    release build compiles.
List<String> releaseConfigProblems({
  required String apiBaseUrl,
  required String certificatePins,
  required bool allowUnpinnedRelease,
}) {
  final List<String> problems = <String>[];

  final Uri? uri = Uri.tryParse(apiBaseUrl);
  final String host = uri?.host ?? '';
  if (uri == null || host.isEmpty) {
    problems.add(
      '${BuildDefines.apiBaseUrl} is not an absolute URL: "$apiBaseUrl".',
    );
  } else if (uri.scheme != 'https') {
    problems.add(
      '${BuildDefines.apiBaseUrl} must use https, got "${uri.scheme}".',
    );
  }

  Set<String>? pins;
  try {
    pins = parseCertificatePins(certificatePins);
  } on FormatException catch (error) {
    problems.add(
      '${BuildDefines.certificatePins} has a malformed entry '
      '"${error.source}": ${error.message}.',
    );
  }

  if (!allowUnpinnedRelease) {
    if (host == 'example' || host.endsWith('.example')) {
      problems.add(
        '${BuildDefines.apiBaseUrl} points at the placeholder host "$host"; '
        'a release build needs the real API host.',
      );
    }
    if (pins != null && pins.length < minimumReleasePins) {
      problems.add(
        '${BuildDefines.certificatePins} has ${pins.length} pin(s); a '
        'release build needs at least $minimumReleasePins (primary and '
        'backup).',
      );
    }
  }
  return problems;
}

/// Throws a [StateError] listing every problem found by
/// [releaseConfigProblems]. Called by `bootstrap()` in release builds before
/// anything touches the network.
void ensureReleaseConfig({
  required String apiBaseUrl,
  required String certificatePins,
  required bool allowUnpinnedRelease,
}) {
  final List<String> problems = releaseConfigProblems(
    apiBaseUrl: apiBaseUrl,
    certificatePins: certificatePins,
    allowUnpinnedRelease: allowUnpinnedRelease,
  );
  if (problems.isNotEmpty) {
    throw StateError(
      'This release build is misconfigured and refuses to start:\n'
      '${problems.map((String p) => '  - $p').join('\n')}\n'
      'Pass the values with --dart-define (see flutter/README.md). '
      '--dart-define=${BuildDefines.allowUnpinnedRelease}=true skips the '
      'placeholder-host and pin-count checks for CI compile checks only.',
    );
  }
}
