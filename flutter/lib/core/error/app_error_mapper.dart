import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:profitnet/core/error/app_error.dart';
import 'package:profitnet/core/error/problem_dto.dart';

/// Converts transport-level failures into [AppError].
abstract final class AppErrorMapper {
  static const String _retryAfterHeader = 'retry-after';

  /// Maps any error thrown by a Dio call.
  static AppError fromObject(Object error) => switch (error) {
    final AppError appError => appError,
    final DioException dioException => fromDioException(dioException),
    _ => const AppError.unknown(),
  };

  static AppError fromDioException(DioException exception) {
    // An interceptor may already have produced the final error.
    final Object? inner = exception.error;
    if (inner is AppError) {
      return inner;
    }
    final Response<dynamic>? response = exception.response;
    if (response != null) {
      return fromResponse(
        status: response.statusCode,
        body: response.data,
        retryAfterHeader: response.headers.value(_retryAfterHeader),
      );
    }
    return switch (exception.type) {
      DioExceptionType.connectionError => const AppError.network(),
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => const AppError.timeout(),
      _ => const AppError.unknown(),
    };
  }

  /// Maps an error response. [body] may be a decoded JSON map or, when the
  /// transformer did not recognise the content type, the raw JSON text.
  /// [retryAfterHeader] is the raw `Retry-After` header, if any.
  static AppError fromResponse({
    required int? status,
    required Object? body,
    String? retryAfterHeader,
  }) {
    final ProblemDto? problem = _parseProblem(body);
    final int? effectiveStatus = status ?? problem?.status;
    final String code = problem?.code ?? AppErrorCode.unknown;
    final bool rateLimited =
        code == AppErrorCode.rateLimited || effectiveStatus == 429;
    // The header wins over the body; a rate-limited response that names no
    // delay gets the shared default.
    final int? retryAfter =
        parseRetryAfterSeconds(retryAfterHeader) ??
        _nonNegative(problem?.retryAfterSeconds) ??
        (rateLimited ? AppError.defaultRetryAfterSeconds : null);
    return AppError(
      code: code,
      status: effectiveStatus,
      retryAfterSeconds: retryAfter,
      fieldErrors: problem?.errors ?? const <String, List<String>>{},
    );
  }

  /// Parses the delta-seconds form of `Retry-After` (the only form the
  /// contract uses). An HTTP-date, a negative or a malformed value yields
  /// `null`.
  static int? parseRetryAfterSeconds(String? header) {
    if (header == null) {
      return null;
    }
    final String value = header.trim();
    if (!RegExp(r'^[0-9]{1,9}$').hasMatch(value)) {
      return null;
    }
    return int.parse(value);
  }

  static int? _nonNegative(int? value) =>
      value == null || value < 0 ? null : value;

  static ProblemDto? _parseProblem(Object? body) {
    try {
      final Object? decoded = body is String ? jsonDecode(body) : body;
      if (decoded is Map<String, dynamic>) {
        return ProblemDto.fromJson(decoded);
      }
    } on Object {
      // Not a problem document (HTML error page, truncated body...).
    }
    return null;
  }
}
