import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/error/app_error.dart';

/// Turns whatever a step threw into the [AppError] to show.
///
/// An [AppError] passes through. Anything else (a secure-storage or
/// database failure, a programming error) is logged by type under
/// [operation] and becomes [AppError.unknown], so that no screen is ever
/// left waiting on a failure it does not understand.
AppError appErrorFrom(
  Object error,
  StackTrace stackTrace, {
  required AppLogger logger,
  required String operation,
}) {
  if (error is AppError) {
    return error;
  }
  logger.error(
    'unexpected_failure',
    operation: operation,
    error: error,
    stackTrace: stackTrace,
  );
  return const AppError.unknown();
}
