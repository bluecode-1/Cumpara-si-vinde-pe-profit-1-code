/// A phone number a code was requested for, and when it was saved.
final class SavedPhone {
  const SavedPhone({required this.phone, required this.savedAt});

  /// E.164 form, e.g. `+40712345678`.
  final String phone;
  final DateTime savedAt;

  // Phone numbers must never end up in logs or crash reports.
  @override
  String toString() => 'SavedPhone(<redacted>, savedAt: $savedAt)';
}

/// Local persistence of the phone number entered on the Phone step while
/// nobody is signed in (spec 7.5); implemented on Drift.
abstract interface class PendingPhoneStore {
  Future<SavedPhone?> read();

  /// Replaces the saved number with [phone], saved at [savedAt].
  Future<void> save(String phone, DateTime savedAt);

  Future<void> clear();
}

/// Volatile implementation for tests.
final class InMemoryPendingPhoneStore implements PendingPhoneStore {
  InMemoryPendingPhoneStore([this.saved]);

  SavedPhone? saved;

  @override
  Future<SavedPhone?> read() async => saved;

  @override
  Future<void> save(String phone, DateTime savedAt) async =>
      saved = SavedPhone(phone: phone, savedAt: savedAt);

  @override
  Future<void> clear() async => saved = null;
}
