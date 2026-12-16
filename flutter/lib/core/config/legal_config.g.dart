// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'legal_config.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(legalConfig)
final legalConfigProvider = LegalConfigProvider._();

final class LegalConfigProvider
    extends $FunctionalProvider<LegalConfig, LegalConfig, LegalConfig>
    with $Provider<LegalConfig> {
  LegalConfigProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'legalConfigProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$legalConfigHash();

  @$internal
  @override
  $ProviderElement<LegalConfig> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  LegalConfig create(Ref ref) {
    return legalConfig(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LegalConfig value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LegalConfig>(value),
    );
  }
}

String _$legalConfigHash() => r'6f4bbf37b212776ee77c931bee7c4905beb81642';
