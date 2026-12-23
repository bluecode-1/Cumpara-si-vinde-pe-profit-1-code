// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'drift_pending_phone_store.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(pendingPhoneStore)
final pendingPhoneStoreProvider = PendingPhoneStoreProvider._();

final class PendingPhoneStoreProvider
    extends
        $FunctionalProvider<
          PendingPhoneStore,
          PendingPhoneStore,
          PendingPhoneStore
        >
    with $Provider<PendingPhoneStore> {
  PendingPhoneStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pendingPhoneStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pendingPhoneStoreHash();

  @$internal
  @override
  $ProviderElement<PendingPhoneStore> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PendingPhoneStore create(Ref ref) {
    return pendingPhoneStore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PendingPhoneStore value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PendingPhoneStore>(value),
    );
  }
}

String _$pendingPhoneStoreHash() => r'f0e264c378cf8a39d81cd362e14b1cdac406e991';
