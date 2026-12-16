import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/diagnostics/crash_reporter.dart';
import 'package:profitnet/core/diagnostics/global_error_handlers.dart';
import 'package:profitnet/core/localization/app_language.dart';

final class _RecordingCrashReporter implements CrashReporter {
  final List<(Object, bool, String?)> recorded = <(Object, bool, String?)>[];

  @override
  void recordError(
    Object error,
    StackTrace? stackTrace, {
    required bool fatal,
    String? context,
  }) => recorded.add((error, fatal, context));
}

final class _ThrowingLogger implements AppLogger {
  @override
  void log(
    LogLevel level,
    String event, {
    String? operation,
    int? status,
    Object? error,
    StackTrace? stackTrace,
  }) => throw StateError('logger down');
}

/// An error whose message carries personal data.
final class _LeakyError implements Exception {
  @override
  String toString() => 'failed for +40712345678';
}

void main() {
  group('global error handlers (X-14)', () {
    late FlutterExceptionHandler? savedFlutterHandler;
    late bool Function(Object, StackTrace)? savedPlatformHandler;

    setUp(() {
      savedFlutterHandler = FlutterError.onError;
      savedPlatformHandler = PlatformDispatcher.instance.onError;
    });

    tearDown(() {
      FlutterError.onError = savedFlutterHandler;
      PlatformDispatcher.instance.onError = savedPlatformHandler;
    });

    test('framework and platform errors reach the log and the crash '
        'reporter', () {
      final RecordingLogger logger = RecordingLogger();
      final _RecordingCrashReporter reporter = _RecordingCrashReporter();
      FlutterError.onError = (_) {};
      installGlobalErrorHandlers(logger: logger, crashReporter: reporter);

      final StateError framework = StateError('build');
      FlutterError.onError!(FlutterErrorDetails(exception: framework));
      final ArgumentError platform = ArgumentError('async');
      final bool handled = PlatformDispatcher.instance.onError!(
        platform,
        StackTrace.current,
      );

      expect(handled, isTrue);
      expect(reporter.recorded, <(Object, bool, String?)>[
        (framework, false, 'flutter_error'),
        (platform, true, 'platform_error'),
      ]);
      expect(logger.lines, <String>[
        'error flutter_error error=StateError',
        'error platform_error error=ArgumentError',
      ]);
    });

    test('only the error type is logged, never its message', () {
      final RecordingLogger logger = RecordingLogger();
      reportUncaughtError(
        _LeakyError(),
        null,
        logger: logger,
        crashReporter: const NoopCrashReporter(),
        source: 'zone_error',
        fatal: true,
      );

      expect(logger.lines.single, isNot(contains('+40712345678')));
      expect(logger.lines.single, contains('zone_error'));
    });

    test('a failing logger does not break the handler', () {
      expect(
        () => reportUncaughtError(
          StateError('x'),
          null,
          logger: _ThrowingLogger(),
          crashReporter: const NoopCrashReporter(),
          source: 'zone_error',
          fatal: true,
        ),
        returnsNormally,
      );
    });
  });

  group('AppLanguage', () {
    const List<Locale> supported = <Locale>[Locale('en'), Locale('ro')];

    test('the first supported device language wins', () {
      expect(
        AppLanguage.resolve(const <Locale>[
          Locale('de', 'DE'),
          Locale('en', 'GB'),
          Locale('ro', 'RO'),
        ], supported),
        const Locale('en'),
      );
    });

    test('Romanian when no device language is supported', () {
      expect(
        AppLanguage.resolve(const <Locale>[Locale('hu')], supported),
        const Locale('ro'),
      );
      expect(AppLanguage.resolve(null, supported), const Locale('ro'));
    });
  });
}
