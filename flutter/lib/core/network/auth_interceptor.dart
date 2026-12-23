import 'dart:async';

import 'package:dio/dio.dart';
import 'package:profitnet/core/error/app_error.dart';
import 'package:profitnet/core/network/retry_interceptor.dart';
import 'package:profitnet/core/security/auth_tokens.dart';
import 'package:profitnet/core/security/session_tokens.dart';

/// Attaches the access token to authenticated requests and keeps it fresh
/// (spec 7.1):
///
///  * a token that expires within a minute is refreshed *before* the
///    request, so an expiry does not cost a failed round trip;
///  * a 401 triggers exactly one refresh, shared by all concurrent
///    requests, followed by one retry of each failed request;
///  * the session is cleared (the router then sends the user back to
///    Welcome) only when the server rejects the refresh token, or when the
///    retried request is answered with 401 again. Any other refresh failure
///    (offline, 5xx, 429, unreadable answer) keeps the session and fails
///    the request with that error.
///
/// The tokens themselves live in [SessionTokens], which also guarantees
/// that a refresh in flight cannot undo a logout.
final class AuthInterceptor extends Interceptor {
  AuthInterceptor({
    required this._session,
    required this._refresh,
    required this._retry,
    required this._onSessionExpired,
  });

  /// `Options.extra` key; set to `false` for endpoints declared with
  /// `security: []` in the contract.
  static const String requiresAuthKey = 'requiresAuth';
  static const String _retriedKey = 'authRetried';
  static const String _authorization = 'Authorization';

  /// Options for endpoints that must not carry the access token.
  static Options public() =>
      Options(extra: <String, Object?>{requiresAuthKey: false});

  final SessionTokens _session;
  final TokenRefresher _refresh;
  final RequestRetrier _retry;
  final Future<void> Function() _onSessionExpired;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!_requiresAuth(options)) {
      return handler.next(options);
    }
    try {
      // Waits for a refresh in flight: do not send a token that is known
      // to be about to be replaced.
      AuthTokens? tokens = await _session.readSettled();
      if (tokens != null && _session.needsProactiveRefresh(tokens)) {
        try {
          tokens = await _session.refresh(
            _refresh,
            staleAccessToken: tokens.accessToken,
            onRejected: _onSessionExpired,
          );
          if (tokens == null) {
            return handler.reject(_sessionExpired(options));
          }
        } on Object {
          // Transient failure: the current token may still be accepted.
        }
      }
      if (tokens != null) {
        options.headers[_authorization] = 'Bearer ${tokens.accessToken}';
      }
      handler.next(options);
    } on Object catch (error, stackTrace) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: error,
          stackTrace: stackTrace,
        ),
      );
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final RequestOptions options = err.requestOptions;
    if (err.response?.statusCode != 401 || !_requiresAuth(options)) {
      return handler.next(err);
    }
    try {
      if (options.extra[_retriedKey] == true) {
        // The freshly refreshed token was refused as well: this session
        // cannot be repaired from here.
        await _expireIfCurrent(_bearerToken(options));
        return handler.next(
          err.copyWith(error: const AppError.sessionExpired()),
        );
      }
      final AuthTokens? tokens = await _session.refresh(
        _refresh,
        staleAccessToken: _bearerToken(options),
        onRejected: _onSessionExpired,
      );
      if (tokens == null) {
        return handler.next(
          err.copyWith(error: const AppError.sessionExpired()),
        );
      }
      options.extra[_retriedKey] = true;
      options.headers[_authorization] = 'Bearer ${tokens.accessToken}';
      handler.resolve(await _retry(options));
    } on DioException catch (failure) {
      // Either the refresh failed for a transient reason or the retry
      // failed; the retry already went through every interceptor.
      handler.reject(failure);
    } on Object catch (error, stackTrace) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: error,
          stackTrace: stackTrace,
        ),
      );
    }
  }

  /// Clears the session, unless it has already been replaced by a newer
  /// one than the request was sent with.
  Future<void> _expireIfCurrent(String? rejectedAccessToken) async {
    final AuthTokens? current = await _session.read();
    if (current == null || current.accessToken != rejectedAccessToken) {
      return;
    }
    await _session.clear();
    await _onSessionExpired();
  }

  static DioException _sessionExpired(RequestOptions options) => DioException(
    requestOptions: options,
    error: const AppError.sessionExpired(),
  );

  static bool _requiresAuth(RequestOptions options) =>
      options.extra[requiresAuthKey] != false;

  static String? _bearerToken(RequestOptions options) {
    final Object? header = options.headers[_authorization];
    const String prefix = 'Bearer ';
    return header is String && header.startsWith(prefix)
        ? header.substring(prefix.length)
        : null;
  }
}
