import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/error/app_error.dart';
import 'package:profitnet/core/error/failure_handling.dart';
import 'package:profitnet/core/location/location_service.dart';
import 'package:profitnet/core/model/geo_point.dart';
import 'package:profitnet/core/session/session_controller.dart';
import 'package:profitnet/features/onboarding/di/onboarding_providers.dart';
import 'package:profitnet/features/onboarding/domain/city.dart';
import 'package:profitnet/features/onboarding/domain/coordinate_rounding.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_models.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_repository.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_step.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'location_controller.freezed.dart';
part 'location_controller.g.dart';

/// Why the device location could not be used (spec 7.7).
enum LocationIssue {
  /// The permission was declined; it can be asked again.
  denied,

  /// The permission was declined for good: only the app settings help.
  deniedForever,

  /// Permission is fine but there is no position (services off, time-out).
  unavailable,
}

/// The request a [LocationState] is waiting for; tells the screen which
/// button shows the progress indicator (F-10).
enum LocationAction {
  /// "Use my location": permission, position, then saving.
  deviceLocation,

  /// A city picked from the list is being saved.
  city,
}

@freezed
abstract class LocationState with _$LocationState {
  const factory LocationState({
    /// `null` when idle.
    LocationAction? pending,

    /// Set when the device location could not be used: the screen explains
    /// why and points the user to the city list.
    LocationIssue? issue,
    AppError? error,
  }) = _LocationState;

  const LocationState._();

  /// Whether a request is running; both buttons are disabled meanwhile.
  bool get isBusy => pending != null;
}

/// Step 6: sets the approximate home area, from the device location or
/// from a manually chosen city.
@riverpod
class LocationController extends _$LocationController {
  @override
  LocationState build() => const LocationState();

  /// Asks for the device location. With the permission granted, the
  /// `LOCATION` consent is recorded and the rounded position is saved.
  Future<void> useMyLocation() async {
    if (state.isBusy) {
      return;
    }
    final LocationService locationService = ref.read(locationServiceProvider);
    final OnboardingRepository repository = ref.read(
      onboardingRepositoryProvider,
    );
    final SessionController session = ref.read(
      sessionControllerProvider.notifier,
    );
    final AppLogger logger = ref.read(appLoggerProvider);
    state = const LocationState(pending: LocationAction.deviceLocation);
    LocationResult result;
    try {
      result = await locationService.currentLocation();
    } on Object catch (error, stackTrace) {
      // The service promises not to throw; should it, the spinner must
      // still end (F-2) and the city list stays available.
      logger.error(
        'location_lookup_failed',
        operation: 'location',
        error: error,
        stackTrace: stackTrace,
      );
      result = const LocationUnavailable();
    }
    final LocationIssue? issue = switch (result) {
      LocationFound() => null,
      LocationPermissionDenied() => LocationIssue.denied,
      LocationPermissionDeniedForever() => LocationIssue.deniedForever,
      LocationUnavailable() => LocationIssue.unavailable,
    };
    if (result is! LocationFound || issue != null) {
      if (ref.mounted) {
        state = LocationState(issue: issue);
      }
      return;
    }
    await _save(
      repository,
      session,
      logger,
      result.point,
      recordLocationConsent: true,
      keepIssue: null,
    );
  }

  /// Uses the coordinates of [city]; no location permission is involved.
  Future<void> pickCity(City city) async {
    if (state.isBusy) {
      return;
    }
    final LocationIssue? keepIssue = state.issue;
    state = state.copyWith(pending: LocationAction.city, error: null);
    await _save(
      ref.read(onboardingRepositoryProvider),
      ref.read(sessionControllerProvider.notifier),
      ref.read(appLoggerProvider),
      city.location,
      recordLocationConsent: false,
      keepIssue: keepIssue,
    );
  }

  /// Opens the app's system settings, after a permanent denial.
  Future<void> openSettings() =>
      ref.read(locationServiceProvider).openAppSettings();

  Future<void> _save(
    OnboardingRepository repository,
    SessionController session,
    AppLogger logger,
    GeoPoint point, {
    required bool recordLocationConsent,
    required LocationIssue? keepIssue,
  }) async {
    try {
      if (recordLocationConsent) {
        await repository.saveConsents(const <ConsentDecision>[
          ConsentDecision(purpose: ConsentPurpose.location, granted: true),
        ]);
      }
      // Only the ~1 km area leaves the device, never the exact position.
      await repository.updateHomeLocation(roundForPrivacy(point));
      await session.advanceTo(OnboardingStep.interests.key);
    } on Object catch (error, stackTrace) {
      if (ref.mounted) {
        state = LocationState(
          issue: keepIssue,
          error: appErrorFrom(
            error,
            stackTrace,
            logger: logger,
            operation: 'location_save',
          ),
        );
      }
    }
  }
}
