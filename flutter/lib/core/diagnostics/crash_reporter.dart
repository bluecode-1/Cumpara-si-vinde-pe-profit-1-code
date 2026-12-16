import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'crash_reporter.g.dart';

/// Hook for a crash reporting service. The default does nothing; a real
/// backend (Crashlytics, Sentry...) is plugged in by overriding
/// [crashReporterProvider].
///
/// Implementations receive the error object itself, so they must apply the
/// same privacy rule as the log: no phone numbers, codes, tokens or names.
/// The app's own error types redact themselves in `toString()`.
abstract interface class CrashReporter {
  /// Records an error nobody handled. [fatal] is `true` when the framework
  /// or the platform could not continue normally.
  void recordError(
    Object error,
    StackTrace? stackTrace, {
    required bool fatal,
    String? context,
  });
}

final class NoopCrashReporter implements CrashReporter {
  const NoopCrashReporter();

  @override
  void recordError(
    Object error,
    StackTrace? stackTrace, {
    required bool fatal,
    String? context,
  }) {}
}

@Riverpod(keepAlive: true)
CrashReporter crashReporter(Ref ref) => const NoopCrashReporter();
