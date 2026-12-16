import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:profitnet/app/app.dart';
import 'package:profitnet/core/config/release_config.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/diagnostics/crash_reporter.dart';
import 'package:profitnet/core/diagnostics/global_error_handlers.dart';
import 'package:profitnet/core/network/api_config.dart';
import 'package:profitnet/core/session/server_profile.dart';
import 'package:profitnet/core/session/session_controller.dart';
import 'package:profitnet/features/onboarding/di/onboarding_providers.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_models.dart';

/// Starts the app.
///
///  1. Release builds check their configuration first (spec 7.9) and refuse
///     to start, with a [StateError] that lists every problem, before
///     anything touches the network.
///  2. Errors nobody catches go to the log and the crash reporter
///     ([FlutterError.onError], [PlatformDispatcher.onError] and a guarded
///     zone).
///  3. The persisted session is restored before the first frame, so the
///     router opens directly on the right screen. Restoring never prevents
///     the app from starting.
Future<void> bootstrap() async {
  if (kReleaseMode) {
    ensureReleaseConfig(
      apiBaseUrl: ApiConfig.environmentBaseUrl,
      certificatePins: ApiConfig.environmentCertificatePins,
      allowUnpinnedRelease: ApiConfig.environmentAllowUnpinnedRelease,
    );
  }

  final ProviderContainer container = ProviderContainer();
  final AppLogger logger = container.read(appLoggerProvider);
  final CrashReporter crashReporter = container.read(crashReporterProvider);

  await runZonedGuarded<Future<void>>(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      installGlobalErrorHandlers(logger: logger, crashReporter: crashReporter);
      await restoreSession(container);
      runApp(
        UncontrolledProviderScope(
          container: container,
          child: const ProfitNetApp(),
        ),
      );
    },
    (Object error, StackTrace stackTrace) => reportUncaughtError(
      error,
      stackTrace,
      logger: logger,
      crashReporter: crashReporter,
      source: 'zone_error',
      fatal: true,
    ),
  );
}

/// Restores the session, reconciling an unfinished onboarding with
/// `GET /me`. Never throws (F-1): the app must start whatever happens.
@visibleForTesting
Future<void> restoreSession(ProviderContainer container) async {
  try {
    await container
        .read(sessionControllerProvider.notifier)
        .restore(
          fetchServerProfile: () async {
            final UserProfile profile = await container
                .read(onboardingRepositoryProvider)
                .currentProfile();
            return ServerProfile(
              displayName: profile.displayName,
              onboardingCompleted: profile.onboardingCompleted,
            );
          },
        );
  } on Object catch (error, stackTrace) {
    container
        .read(appLoggerProvider)
        .error(
          'bootstrap_restore_failed',
          error: error,
          stackTrace: stackTrace,
        );
  }
}
