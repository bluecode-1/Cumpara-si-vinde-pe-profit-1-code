import 'package:flutter/foundation.dart';
import 'package:profitnet/core/config/release_config.dart';
import 'package:profitnet/core/network/certificate_pinning.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'api_config.g.dart';

/// Where and how the app talks to the backend.
final class ApiConfig {
  const ApiConfig({
    required this.baseUrl,
    this.useFakeApi = false,
    this.pinning = CertificatePinning.disabled,
  });

  /// Reads the compile-time configuration:
  ///
  ///  * `--dart-define=API_BASE_URL=...` (defaults to the staging
  ///    placeholder host);
  ///  * `--dart-define=CERTIFICATE_PINS=sha256/...,sha256/...` - the SPKI
  ///    pins, comma separated (none by default: pinning is then off);
  ///  * `--dart-define=FAKE_API=true` serves `api/fixtures` instead of calling
  ///    the network. The flag is ignored in release builds.
  ///
  /// Throws a [FormatException] when a pin is malformed. Release builds are
  /// additionally checked by `ensureReleaseConfig` in `bootstrap()`.
  factory ApiConfig.fromEnvironment() => ApiConfig(
    baseUrl: environmentBaseUrl,
    useFakeApi: _fakeApiEnabled,
    pinning: CertificatePinning(
      pins: parseCertificatePins(environmentCertificatePins),
    ),
  );

  static bool get _fakeApiEnabled => !kReleaseMode && environmentFakeApi;

  /// The raw `FAKE_API` define.
  static const bool environmentFakeApi = bool.fromEnvironment(
    BuildDefines.fakeApi,
  );

  /// The raw `API_BASE_URL` define.
  static const String environmentBaseUrl = String.fromEnvironment(
    BuildDefines.apiBaseUrl,
    defaultValue: BuildDefaults.apiBaseUrl,
  );

  /// The raw `CERTIFICATE_PINS` define.
  static const String environmentCertificatePins = String.fromEnvironment(
    BuildDefines.certificatePins,
  );

  /// The raw `ALLOW_UNPINNED_RELEASE` define.
  static const bool environmentAllowUnpinnedRelease = bool.fromEnvironment(
    BuildDefines.allowUnpinnedRelease,
  );

  final String baseUrl;

  /// Development only. The fake is additionally guarded by `kReleaseMode`
  /// where it is installed, so it is tree-shaken out of release builds.
  final bool useFakeApi;

  final CertificatePinning pinning;
}

@Riverpod(keepAlive: true)
ApiConfig apiConfig(Ref ref) => ApiConfig.fromEnvironment();
