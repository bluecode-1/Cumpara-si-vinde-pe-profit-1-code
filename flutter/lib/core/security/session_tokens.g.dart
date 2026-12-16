// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'session_tokens.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(sessionTokens)
final sessionTokensProvider = SessionTokensProvider._();

final class SessionTokensProvider
    extends $FunctionalProvider<SessionTokens, SessionTokens, SessionTokens>
    with $Provider<SessionTokens> {
  SessionTokensProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'sessionTokensProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$sessionTokensHash();

  @$internal
  @override
  $ProviderElement<SessionTokens> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SessionTokens create(Ref ref) {
    return sessionTokens(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SessionTokens value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SessionTokens>(value),
    );
  }
}

String _$sessionTokensHash() => r'88b65b02cc082e1758e0fd6b523cad67a5605b75';
