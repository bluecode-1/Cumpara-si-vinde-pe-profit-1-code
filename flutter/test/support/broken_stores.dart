import 'package:profitnet/core/security/auth_tokens.dart';
import 'package:profitnet/core/security/token_store.dart';
import 'package:profitnet/core/session/pending_phone_store.dart';
import 'package:profitnet/core/session/session_progress_store.dart';

/// A token store whose every operation fails, like a broken Keystore.
final class BrokenTokenStore implements TokenStore {
  @override
  Future<AuthTokens?> read() async => throw StateError('keystore');

  @override
  Future<void> write(AuthTokens tokens) async => throw StateError('keystore');

  @override
  Future<void> clear() async => throw StateError('keystore');
}

/// A progress store whose every operation fails, like a corrupt database.
final class BrokenProgressStore implements SessionProgressStore {
  @override
  Future<SessionProgress?> read() async => throw StateError('sqlite');

  @override
  Future<void> write(SessionProgress progress) async =>
      throw StateError('sqlite');

  @override
  Future<void> clear() async => throw StateError('sqlite');
}

/// A phone store whose every operation fails, like a corrupt database.
final class BrokenPendingPhoneStore implements PendingPhoneStore {
  @override
  Future<SavedPhone?> read() async => throw StateError('sqlite');

  @override
  Future<void> save(String phone, DateTime savedAt) async =>
      throw StateError('sqlite');

  @override
  Future<void> clear() async => throw StateError('sqlite');
}

/// The platform side of secure storage, failing on demand.
final class FlakySecureKeyValueStore implements SecureKeyValueStore {
  final InMemorySecureKeyValueStore inner = InMemorySecureKeyValueStore();

  bool failReads = false;
  bool failWrites = false;
  int writes = 0;

  @override
  Future<String?> read(String key) async {
    if (failReads) {
      throw StateError('keystore read');
    }
    return inner.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    writes++;
    if (failWrites) {
      throw StateError('keystore write');
    }
    await inner.write(key, value);
  }

  @override
  Future<void> delete(String key) => inner.delete(key);
}
