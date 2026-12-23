import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

/// Adds the headers every request carries (spec 7.2):
///
///  * `Accept-Language` - the app language (`ro` or `en`), read when the
///    request is sent;
///  * `Idempotency-Key` - on `POST`, `PUT` and `PATCH`, a fresh UUID per
///    logical call. Automatic repeats of the same call (after a 401, or by
///    the retry interceptor) re-send the same `RequestOptions`, where the
///    key is already present and is left alone, so the server can recognise
///    them as the same operation.
final class RequestHeadersInterceptor extends Interceptor {
  RequestHeadersInterceptor({
    required this._language,
    String Function()? newIdempotencyKey,
  }) : _newIdempotencyKey = newIdempotencyKey ?? const Uuid().v4;

  static const String acceptLanguage = 'Accept-Language';
  static const String idempotencyKey = 'Idempotency-Key';

  static const Set<String> _mutatingMethods = <String>{'POST', 'PUT', 'PATCH'};

  final String Function() _language;
  final String Function() _newIdempotencyKey;

  /// The idempotency key of [options], if it has one.
  static String? idempotencyKeyOf(RequestOptions options) {
    for (final MapEntry<String, dynamic> header in options.headers.entries) {
      final Object? value = header.value;
      if (header.key.toLowerCase() == idempotencyKey.toLowerCase() &&
          value is String &&
          value.isNotEmpty) {
        return value;
      }
    }
    return null;
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.headers[acceptLanguage] = _language();
    if (_mutatingMethods.contains(options.method.toUpperCase()) &&
        idempotencyKeyOf(options) == null) {
      options.headers[idempotencyKey] = _newIdempotencyKey();
    }
    handler.next(options);
  }
}
