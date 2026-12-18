import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:profitnet/core/security/auth_tokens.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'token_store.g.dart';

/// Persists the session tokens. The only implementation used in production
/// is backed by the platform Keystore / Keychain.
///
/// Application code does not use this directly: every read and write goes
/// through `SessionTokens`, the single owner of the session.
abstract interface class TokenStore {
  Future<AuthTokens?> read();

  Future<void> write(AuthTokens tokens);

  Future<void> clear();
}

/// The part of `FlutterSecureStorage` the app uses; lets tests substitute
/// the platform channel.
abstract interface class SecureKeyValueStore {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);
}

/// [SecureKeyValueStore] on `flutter_secure_storage` (Android
/// Keystore-encrypted preferences, iOS Keychain).
final class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  const FlutterSecureKeyValueStore([this._storage = secureStorage]);

  /// The options are spelled out rather than left to the plugin's defaults
  /// (F-11), so a plugin upgrade cannot change them silently; hence the
  /// "redundant" arguments.
  ///
  /// The default names are kept (no `storageNamespace`): changing them would
  /// orphan the sessions already stored. The Android backup rules
  /// (`android/app/src/main/res/xml/`) exclude exactly these files.
  static const FlutterSecureStorage secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      // AES-GCM data, key wrapped with RSA-OAEP in the Android Keystore
      // (the plugin's standard, non-biometric configuration, API 23+).
      keyCipherAlgorithm:
          // ignore: avoid_redundant_argument_values
          KeyCipherAlgorithm.RSA_ECB_OAEPwithSHA_256andMGF1Padding,
      // ignore: avoid_redundant_argument_values
      storageCipherAlgorithm: StorageCipherAlgorithm.AES_GCM_NoPadding,
      // A value that cannot be decrypted (e.g. restored onto another device
      // or after a Keystore reset) is wiped: the user is signed out instead
      // of the app failing on every start.
      // ignore: avoid_redundant_argument_values
      resetOnError: true,
      // Data written with older algorithms is re-encrypted, with a backup
      // copy kept until the migration has finished.
      // ignore: avoid_redundant_argument_values
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
    iOptions: IOSOptions(
      // Readable by background tasks after the first unlock, never
      // migrated to another device through backups.
      // ignore: avoid_redundant_argument_values
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Volatile [SecureKeyValueStore] for tests.
final class InMemorySecureKeyValueStore implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// [TokenStore] on secure storage.
///
/// The pair and its expiry are one JSON value under one key, so a write is
/// atomic: a crash can never leave a new access token next to an old
/// refresh token (which the server would later treat as token reuse).
///
/// **Older format.** Builds before this change wrote the two tokens under
/// two keys. Such a pair is still accepted: [read] migrates it to the
/// single value (without an expiry, so the first request simply runs into a
/// 401 and refreshes) and removes the old keys. The old keys are never
/// written again.
final class SecureTokenStore implements TokenStore {
  const SecureTokenStore([this._storage = const FlutterSecureKeyValueStore()]);

  static const String sessionKey = 'session.tokens';
  static const String legacyAccessKey = 'session.access_token';
  static const String legacyRefreshKey = 'session.refresh_token';

  static const String _access = 'accessToken';
  static const String _refresh = 'refreshToken';
  static const String _expiresAt = 'accessTokenExpiresAt';

  final SecureKeyValueStore _storage;

  @override
  Future<AuthTokens?> read() async {
    final String? stored = await _storage.read(sessionKey);
    if (stored != null) {
      // An unreadable value is as good as no session.
      return _decode(stored);
    }
    final String? access = await _storage.read(legacyAccessKey);
    final String? refresh = await _storage.read(legacyRefreshKey);
    if (access == null || refresh == null) {
      return null;
    }
    final AuthTokens tokens = AuthTokens(
      accessToken: access,
      refreshToken: refresh,
    );
    await write(tokens);
    return tokens;
  }

  @override
  Future<void> write(AuthTokens tokens) async {
    await _storage.write(
      sessionKey,
      jsonEncode(<String, Object?>{
        _access: tokens.accessToken,
        _refresh: tokens.refreshToken,
        _expiresAt: tokens.accessTokenExpiresAt?.toUtc().toIso8601String(),
      }),
    );
    await _deleteLegacy();
  }

  @override
  Future<void> clear() async {
    await _storage.delete(sessionKey);
    await _deleteLegacy();
  }

  Future<void> _deleteLegacy() async {
    await _storage.delete(legacyAccessKey);
    await _storage.delete(legacyRefreshKey);
  }

  static AuthTokens? _decode(String stored) {
    try {
      final Object? json = jsonDecode(stored);
      if (json is! Map<String, dynamic>) {
        return null;
      }
      final Object? access = json[_access];
      final Object? refresh = json[_refresh];
      final Object? expiresAt = json[_expiresAt];
      if (access is! String ||
          access.isEmpty ||
          refresh is! String ||
          refresh.isEmpty) {
        return null;
      }
      return AuthTokens(
        accessToken: access,
        refreshToken: refresh,
        accessTokenExpiresAt: expiresAt is String
            ? DateTime.tryParse(expiresAt)?.toUtc()
            : null,
      );
    } on FormatException {
      return null;
    }
  }
}

/// Volatile [TokenStore] for tests and integration runs that must start from
/// a clean, device-independent state.
final class InMemoryTokenStore implements TokenStore {
  InMemoryTokenStore([this._tokens]);

  AuthTokens? _tokens;

  @override
  Future<AuthTokens?> read() async => _tokens;

  @override
  Future<void> write(AuthTokens tokens) async => _tokens = tokens;

  @override
  Future<void> clear() async => _tokens = null;
}

@Riverpod(keepAlive: true)
TokenStore tokenStore(Ref ref) => const SecureTokenStore();
