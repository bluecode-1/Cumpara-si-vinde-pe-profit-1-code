// Checks the release configuration with the same rules the app applies at
// start-up in release builds (spec 7.9, lib/core/config/release_config.dart).
// Exits with 0 when the configuration is fit for release, 1 when it is not
// and 64 on a usage error.
//
// Run from the package root:
//
//   dart run tool/check_release_config.dart \
//     --api-base-url=https://api.example.ro/v1 \
//     --certificate-pins=sha256/AAA...=,sha256/BBB...= \
//     [--allow-unpinned-release]
//
// Each value is taken from, in order of precedence:
//   1. the command-line option above;
//   2. a Dart define of the same name the app reads
//      (`dart run -DAPI_BASE_URL=... tool/check_release_config.dart`);
//   3. the environment variable of that name (API_BASE_URL,
//      CERTIFICATE_PINS, ALLOW_UNPINNED_RELEASE=true);
//   4. the app's default (the placeholder API host, no pins), so that
//      running it without any input fails, as the app would.
// Empty values count as absent.
import 'dart:io';

import 'package:profitnet/core/config/release_config.dart';

const String _baseUrlOption = '--api-base-url=';
const String _pinsOption = '--certificate-pins=';
const String _allowOption = '--allow-unpinned-release';

void main(List<String> arguments) {
  String? baseUrl;
  String? pins;
  bool? allowUnpinned;
  for (final String argument in arguments) {
    if (argument.startsWith(_baseUrlOption)) {
      baseUrl = argument.substring(_baseUrlOption.length);
    } else if (argument.startsWith(_pinsOption)) {
      pins = argument.substring(_pinsOption.length);
    } else if (argument == _allowOption) {
      allowUnpinned = true;
    } else {
      stderr.writeln(
        'Unknown argument "$argument".\n'
        'Usage: dart run tool/check_release_config.dart '
        '[$_baseUrlOption<url>] [$_pinsOption<pin>,<pin>] [$_allowOption]',
      );
      exitCode = 64;
      return;
    }
  }

  final Map<String, String> environment = Platform.environment;
  const String definedBaseUrl = String.fromEnvironment(BuildDefines.apiBaseUrl);
  const String definedPins = String.fromEnvironment(
    BuildDefines.certificatePins,
  );
  const String definedAllow = String.fromEnvironment(
    BuildDefines.allowUnpinnedRelease,
  );

  // Empty values count as absent.
  String? present(String? value) =>
      value == null || value.isEmpty ? null : value;

  String pick(String? option, String defined, String name, String fallback) =>
      option ?? present(defined) ?? present(environment[name]) ?? fallback;

  final String effectiveBaseUrl = pick(
    baseUrl,
    definedBaseUrl,
    BuildDefines.apiBaseUrl,
    BuildDefaults.apiBaseUrl,
  );
  final String effectivePins = pick(
    pins,
    definedPins,
    BuildDefines.certificatePins,
    '',
  );
  final bool effectiveAllow =
      allowUnpinned ??
      pick(null, definedAllow, BuildDefines.allowUnpinnedRelease, 'false') ==
          'true';

  final List<String> problems = releaseConfigProblems(
    apiBaseUrl: effectiveBaseUrl,
    certificatePins: effectivePins,
    allowUnpinnedRelease: effectiveAllow,
  );
  if (problems.isEmpty) {
    stdout.writeln(
      'Release configuration OK: ${Uri.parse(effectiveBaseUrl).host}'
      '${effectiveAllow ? ' (unpinned release allowed: CI compile check only)' : ''}.',
    );
    return;
  }
  stderr
    ..writeln('Release configuration is NOT fit for release:')
    ..writeln(problems.map((String problem) => '  - $problem').join('\n'))
    ..writeln(
      'Pass the values with --dart-define when building (see '
      'flutter/README.md) and to this tool with $_baseUrlOption and '
      '$_pinsOption.',
    );
  exitCode = 1;
}
