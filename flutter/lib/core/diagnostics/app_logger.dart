import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'package:profitnet/core/error/app_error.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_logger.g.dart';

/// Severity of a log entry.
enum LogLevel { info, warning, error }

/// The app's diagnostic log.
///
/// **Privacy rule (spec 7.10):** an entry is an event name plus a few
/// structured values. Phone numbers, codes, tokens, names and request or
/// response bodies must never be passed in; only the *type* of an error, the
/// operation (endpoint path or operation id) and the HTTP status are. The
/// facade enforces the part it can: an error object is reduced to
/// [describeErrorType] and its message is dropped.
abstract interface class AppLogger {
  void log(
    LogLevel level,
    String event, {
    String? operation,
    int? status,
    Object? error,
    StackTrace? stackTrace,
  });
}

/// Shorthands for the three levels.
extension AppLoggerLevels on AppLogger {
  void info(String event, {String? operation, int? status}) =>
      log(LogLevel.info, event, operation: operation, status: status);

  void warning(String event, {String? operation, int? status, Object? error}) =>
      log(
        LogLevel.warning,
        event,
        operation: operation,
        status: status,
        error: error,
      );

  void error(
    String event, {
    String? operation,
    int? status,
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    LogLevel.error,
    event,
    operation: operation,
    status: status,
    error: error,
    stackTrace: stackTrace,
  );
}

/// A description of [error] that is safe to log: its type and, for the
/// app's own error types, the machine-readable code. Never the message,
/// which may quote user input or a response body.
String describeErrorType(Object error) => switch (error) {
  final AppError appError => 'AppError(${appError.code})',
  final DioException dioException => 'DioException(${dioException.type.name})',
  _ => '${error.runtimeType}',
};

/// One formatted log line, e.g.
/// `token_refresh_failed operation=/auth/refresh status=503 error=DioException(badResponse)`.
String formatLogLine(
  String event, {
  String? operation,
  int? status,
  Object? error,
}) => <String>[
  event,
  if (operation != null) 'operation=$operation',
  if (status != null) 'status=$status',
  if (error != null) 'error=${describeErrorType(error)}',
].join(' ');

/// Writes to the developer log (visible in the IDE, `flutter logs` and the
/// DevTools logging view). Stack traces are attached for errors only.
final class DeveloperLogger implements AppLogger {
  const DeveloperLogger();

  static const String _name = 'profitnet';

  @override
  void log(
    LogLevel level,
    String event, {
    String? operation,
    int? status,
    Object? error,
    StackTrace? stackTrace,
  }) {
    developer.log(
      formatLogLine(event, operation: operation, status: status, error: error),
      name: _name,
      level: switch (level) {
        LogLevel.info => 800,
        LogLevel.warning => 900,
        LogLevel.error => 1000,
      },
      stackTrace: stackTrace,
    );
  }
}

/// Keeps the formatted lines in memory; for tests.
final class RecordingLogger implements AppLogger {
  final List<String> lines = <String>[];

  @override
  void log(
    LogLevel level,
    String event, {
    String? operation,
    int? status,
    Object? error,
    StackTrace? stackTrace,
  }) => lines.add(
    '${level.name} '
    '${formatLogLine(event, operation: operation, status: status, error: error)}',
  );
}

@Riverpod(keepAlive: true)
AppLogger appLogger(Ref ref) => const DeveloperLogger();
