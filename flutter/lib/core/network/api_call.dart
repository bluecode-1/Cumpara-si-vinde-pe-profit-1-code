import 'package:dio/dio.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/error/app_error.dart';
import 'package:profitnet/core/error/app_error_mapper.dart';

/// Runs an API call and converts every failure into an [AppError], so that
/// nothing above the data layer depends on Dio or on JSON decoding details.
///
/// [operation] names the endpoint (e.g. `PATCH /me`) in the log. A response
/// that does not match the contract is logged with the endpoint and the
/// type of the decoding error only - never the body.
Future<T> apiCall<T>(
  Future<T> Function() call, {
  required String operation,
  required AppLogger logger,
}) async {
  try {
    return await call();
  } on DioException catch (error) {
    throw AppErrorMapper.fromDioException(error);
  } on AppError {
    rethrow;
  } on Object catch (error) {
    // JSON shape mismatch: a FormatException, a failed cast (TypeError) or
    // a missing required field.
    logger.error('response_decode_failed', operation: operation, error: error);
    throw const AppError.unknown();
  }
}
