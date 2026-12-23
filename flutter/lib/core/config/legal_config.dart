import 'package:profitnet/core/config/release_config.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'legal_config.g.dart';

/// Where the legal documents live and which version of them the user
/// consents to. Comes from the build configuration, so a new policy version
/// never needs a code change:
///
///  * `--dart-define=LEGAL_TERMS_URL=...`
///  * `--dart-define=LEGAL_PRIVACY_URL=...`
///  * `--dart-define=POLICY_VERSION=...`
final class LegalConfig {
  const LegalConfig({
    required this.termsUrl,
    required this.privacyUrl,
    required this.policyVersion,
  });

  const LegalConfig.fromEnvironment()
    : termsUrl = const String.fromEnvironment(
        BuildDefines.termsUrl,
        defaultValue: BuildDefaults.termsUrl,
      ),
      privacyUrl = const String.fromEnvironment(
        BuildDefines.privacyUrl,
        defaultValue: BuildDefaults.privacyUrl,
      ),
      policyVersion = const String.fromEnvironment(
        BuildDefines.policyVersion,
        defaultValue: BuildDefaults.policyVersion,
      );

  final String termsUrl;
  final String privacyUrl;

  /// Sent as `policyVersion` with every consent decision.
  final String policyVersion;
}

@Riverpod(keepAlive: true)
LegalConfig legalConfig(Ref ref) => const LegalConfig.fromEnvironment();
