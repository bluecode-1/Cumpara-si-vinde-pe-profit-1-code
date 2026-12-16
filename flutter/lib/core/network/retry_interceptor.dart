import 'dart:async';

import 'package:dio/dio.dart';
import 'package:profitnet/core/network/request_headers_interceptor.dart';

/// Re-sends a request through the client the interceptor is installed on.
typedef RequestRetrier = Future<Response<dynamic>> Function(
  RequestOptions options,
);

/// Automatic retries (spec 7.2, `docs/04`):
///
///  * only requests that are safe to repeat: `GET`, and anything carrying
///    an `Idempotency-Key`;
///  * only failures that are likely to pass: the connection could not be
///    established, or the answer was 502, 503 or 504. Time-outs are not
///    retried (the user has already waited long enough) and neither is any
///    other status;
///  * at most two retries, after 300 ms and 900 ms.
///
/// The retry goes through the whole client again and re-sends the same
/// `RequestOptions`, so the idempotency key stays the same. Requests whose
/// body is a one-shot stream cannot be repeated and must not be sent
/// through a client with this interceptor.
final class RetryInterceptor extends Interceptor {
  RetryInterceptor({
    required this._retry,
    this._delays = defaultDelays,
    Future<void> Function(Duration delay)? wait,
  }) : _wait = wait ?? _delay;

  static const List<Duration> defaultDelays = <Duration>[
    Duration(milliseconds: 300),
    Duration(milliseconds: 900),
  ];

  static const Set<int> retryableStatuses = <int>{502, 503, 504};

  /// `RequestOptions.extra` key counting the retries already made.
  static const String attemptKey = 'retryAttempt';

  final RequestRetrier _retry;
  final List<Duration> _delays;
  final Future<void> Function(Duration delay) _wait;

  static Future<void> _delay(Duration delay) => Future<void>.delayed(delay);

  /// Whether repeating the request cannot cause a second side effect.
  static bool isRepeatable(RequestOptions options) =>
      options.method.toUpperCase() == 'GET' ||
      RequestHeadersInterceptor.idempotencyKeyOf(options) != null;

  /// Whether [error] is worth another attempt.
  static bool isTransient(DioException error) => switch (error.type) {
    DioExceptionType.connectionError => true,
    DioExceptionType.badResponse => retryableStatuses.contains(
      error.response?.statusCode,
    ),
    _ => false,
  };

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final RequestOptions options = err.requestOptions;
    final Object? made = options.extra[attemptKey];
    final int attempt = made is int ? made : 0;
    if (attempt >= _delays.length ||
        !isRepeatable(options) ||
        !isTransient(err) ||
        (options.cancelToken?.isCancelled ?? false)) {
      return handler.next(err);
    }
    options.extra[attemptKey] = attempt + 1;
    await _wait(_delays[attempt]);
    try {
      handler.resolve(await _retry(options));
    } on DioException catch (retryError) {
      // Already went through every interceptor of the nested call.
      handler.reject(retryError);
    }
  }
}
