// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'resume_phone.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The phone number (E.164) to resume with: set at start-up when, without a
/// session, a number was saved no more than 24 hours ago (spec 7.5). The
/// router then opens on the Phone step, which shows the number filled in.
/// `null` otherwise, and again once the code has been verified.

@ProviderFor(ResumePhone)
final resumePhoneProvider = ResumePhoneProvider._();

/// The phone number (E.164) to resume with: set at start-up when, without a
/// session, a number was saved no more than 24 hours ago (spec 7.5). The
/// router then opens on the Phone step, which shows the number filled in.
/// `null` otherwise, and again once the code has been verified.
final class ResumePhoneProvider
    extends $NotifierProvider<ResumePhone, String?> {
  /// The phone number (E.164) to resume with: set at start-up when, without a
  /// session, a number was saved no more than 24 hours ago (spec 7.5). The
  /// router then opens on the Phone step, which shows the number filled in.
  /// `null` otherwise, and again once the code has been verified.
  ResumePhoneProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'resumePhoneProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$resumePhoneHash();

  @$internal
  @override
  ResumePhone create() => ResumePhone();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$resumePhoneHash() => r'77dbe95ce44e389a81ac46231f3ef33d718c40e4';

/// The phone number (E.164) to resume with: set at start-up when, without a
/// session, a number was saved no more than 24 hours ago (spec 7.5). The
/// router then opens on the Phone step, which shows the number filled in.
/// `null` otherwise, and again once the code has been verified.

abstract class _$ResumePhone extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
