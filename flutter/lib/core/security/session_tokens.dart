import 'dart:async';

import 'package:clock/clock.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/security/auth_tokens.dart';
import 'package:profitnet/core/security/token_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'session_tokens.g.dart';

/// Exchanges a refresh token for a new pair (`POST /auth/refresh`).
///
/// Must throw [RefreshRejected] when the server refuses the refresh token
/// for good, and anything else for a failure that says nothing about the
/// token (no network, 5xx, 429, an unreadable response).
typedef TokenRefresher = Future<AuthTokens> Function(String refreshToken);

/// The server answered `POST /auth/refresh` with 400, 401 or 403: the
/// refresh token is no longer good and the session is over.
final class RefreshRejected implements Exception {
  const RefreshRejected(this.status);

  final int status;

  @override
  String toString() => 'RefreshRejected(status: $status)';
}

/// The single owner of the session tokens (spec 7.1).
///
/// Saving (sign-in), clearing (logout, expiry) and refreshing all go
/// through this object, which keeps a *generation* counter. Every [save]
/// and [clear] starts a new generation; a refresh remembers the generation
/// it started in and stores its result only if that is still the current
/// one. A refresh that is in flight when the user logs out can therefore
/// never bring the session back.
///
/// Storage writes are serialised, so the generation check and the write it
/// guards cannot be interleaved with a concurrent [clear].
final class SessionTokens {
  SessionTokens({required this._store, required this._logger});

  /// A token that expires within this margin is refreshed before use.
  static const Duration proactiveRefreshMargin = Duration(seconds: 60);

  static const String _refreshOperation = '/auth/refresh';

  final TokenStore _store;
  final AppLogger _logger;

  int _generation = 0;

  /// Tail of the queue of storage mutations, or `null` while none is
  /// running. Dropped once idle, so no completed future outlives the zone
  /// (e.g. a test's) it was created in.
  Future<void>? _mutations;

  /// The refresh currently running, if any (single flight).
  Future<AuthTokens?>? _refreshInFlight;

  /// The stored pair, or `null` when nobody is signed in.
  Future<AuthTokens?> read() => _store.read();

  /// Like [read], but waits for a refresh in flight first, so the caller
  /// does not get a token that is about to be replaced.
  Future<AuthTokens?> readSettled() async {
    final Future<AuthTokens?>? pending = _refreshInFlight;
    if (pending != null) {
      try {
        await pending;
      } on Object {
        // The refresh failed; the stored pair is still the current one.
      }
    }
    return _store.read();
  }

  /// Starts a session with [tokens].
  Future<void> save(AuthTokens tokens) {
    _generation++;
    return _enqueue(() => _store.write(tokens));
  }

  /// Ends the session. Any refresh still in flight loses the right to
  /// store its result from this point on, even before the storage has
  /// actually been wiped.
  Future<void> clear() {
    _generation++;
    return _enqueue(_store.clear);
  }

  /// Whether the access token of [tokens] should be replaced before it is
  /// used.
  bool needsProactiveRefresh(AuthTokens tokens) =>
      tokens.expiresWithin(proactiveRefreshMargin, clock.now());

  /// Returns a pair newer than the one whose access token is
  /// [staleAccessToken], refreshing if nobody else has done so yet.
  /// Concurrent callers share one refresh.
  ///
  ///  * a new pair - the refresh succeeded (or another caller's did);
  ///  * `null` - there is no session any more: nobody is signed in, the
  ///    server rejected the refresh token (the session has then been
  ///    cleared and [onRejected] called, once per refresh however many
  ///    callers share it), or the user signed out while the refresh was
  ///    running;
  ///  * throws - the refresh failed for a transient reason; the session is
  ///    untouched and the error is whatever [refresher] threw.
  Future<AuthTokens?> refresh(
    TokenRefresher refresher, {
    String? staleAccessToken,
    Future<void> Function()? onRejected,
  }) async {
    final Future<AuthTokens?>? pending = _refreshInFlight;
    if (pending != null) {
      return pending;
    }
    final int generation = _generation;
    final AuthTokens? current = await _store.read();
    if (current == null || generation != _generation) {
      return null;
    }
    if (staleAccessToken != null && current.accessToken != staleAccessToken) {
      // Another request already refreshed while this one was in flight.
      return current;
    }
    // Re-check after the await above: a concurrent caller may have started.
    return _refreshInFlight ??= _runRefresh(
      refresher,
      current.refreshToken,
      generation,
      onRejected,
    ).whenComplete(() => _refreshInFlight = null);
  }

  Future<AuthTokens?> _runRefresh(
    TokenRefresher refresher,
    String refreshToken,
    int generation,
    Future<void> Function()? onRejected,
  ) async {
    final AuthTokens tokens;
    try {
      tokens = await refresher(refreshToken);
    } on RefreshRejected catch (rejection) {
      _logger.warning(
        'token_refresh_rejected',
        operation: _refreshOperation,
        status: rejection.status,
      );
      if (generation == _generation) {
        await clear();
        await onRejected?.call();
      }
      return null;
    } on Object catch (error) {
      // Says nothing about the refresh token: keep the session.
      _logger.warning(
        'token_refresh_failed',
        operation: _refreshOperation,
        error: error,
      );
      rethrow;
    }
    final bool stored = await _enqueue(() async {
      if (generation != _generation) {
        return false;
      }
      await _store.write(tokens);
      return true;
    });
    if (!stored) {
      _logger.info('token_refresh_discarded', operation: _refreshOperation);
      return null;
    }
    _logger.info('token_refresh_succeeded', operation: _refreshOperation);
    return tokens;
  }

  /// Runs [mutation] after every mutation queued before it, whether those
  /// succeeded or not.
  Future<T> _enqueue<T>(Future<T> Function() mutation) {
    final Future<void>? previous = _mutations;
    final Future<T> result = previous == null
        ? Future<T>.sync(mutation)
        : previous.then((_) => mutation());
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_mutations, tail)) {
        _mutations = null;
      }
    });
    _mutations = tail;
    return result;
  }
}

@Riverpod(keepAlive: true)
SessionTokens sessionTokens(Ref ref) => SessionTokens(
  store: ref.watch(tokenStoreProvider),
  logger: ref.watch(appLoggerProvider),
);
