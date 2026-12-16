// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_language.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Evaluated for every request (`Accept-Language`), so a language change in
/// the system settings is picked up without a restart.

@ProviderFor(appLanguage)
final appLanguageProvider = AppLanguageProvider._();

/// Evaluated for every request (`Accept-Language`), so a language change in
/// the system settings is picked up without a restart.

final class AppLanguageProvider
    extends
        $FunctionalProvider<
          LanguageResolver,
          LanguageResolver,
          LanguageResolver
        >
    with $Provider<LanguageResolver> {
  /// Evaluated for every request (`Accept-Language`), so a language change in
  /// the system settings is picked up without a restart.
  AppLanguageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appLanguageProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appLanguageHash();

  @$internal
  @override
  $ProviderElement<LanguageResolver> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  LanguageResolver create(Ref ref) {
    return appLanguage(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LanguageResolver value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LanguageResolver>(value),
    );
  }
}

String _$appLanguageHash() => r'7520f0c15a59dba28e48188fa6de86caf00d6ac5';
