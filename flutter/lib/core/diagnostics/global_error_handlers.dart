import 'package:flutter/foundation.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/diagnostics/crash_reporter.dart';

/// Routes every error nobody caught to the log and the crash reporter:
///
///  * [FlutterError.onError] - errors caught by the framework (build,
///    layout, paint, gestures);
///  * [PlatformDispatcher.onError] - errors that reach the root of an
///    isolate (uncaught async errors, platform callbacks).
///
/// The guarded zone in `bootstrap()` reports through [reportUncaughtError]
/// as well.
void installGlobalErrorHandlers({
  required AppLogger logger,
  required CrashReporter crashReporter,
}) {
  final FlutterExceptionHandler? previous = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    // Keeps the red screen / console dump in debug builds.
    previous?.call(details);
    reportUncaughtError(
      details.exception,
      details.stack,
      logger: logger,
      crashReporter: crashReporter,
      source: 'flutter_error',
      fatal: false,
    );
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stackTrace) {
    reportUncaughtError(
      error,
      stackTrace,
      logger: logger,
      crashReporter: crashReporter,
      source: 'platform_error',
      fatal: true,
    );
    // Handled: the app keeps running.
    return true;
  };
}

/// Logs (type only) and reports one uncaught error. Never throws: a failing
/// logger or reporter must not take the error handler down with it.
void reportUncaughtError(
  Object error,
  StackTrace? stackTrace, {
  required AppLogger logger,
  required CrashReporter crashReporter,
  required String source,
  required bool fatal,
}) {
  try {
    logger.error(source, error: error, stackTrace: stackTrace);
    crashReporter.recordError(error, stackTrace, fatal: fatal, context: source);
  } on Object {
    // Nothing sensible is left to do.
  }
}
