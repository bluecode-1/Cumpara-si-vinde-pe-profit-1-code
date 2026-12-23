import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:mocktail/mocktail.dart';
import 'package:profitnet/core/database/drift_pending_phone_store.dart';
import 'package:profitnet/core/database/drift_session_progress_store.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/location/location_service.dart';
import 'package:profitnet/core/platform/link_opener.dart';
import 'package:profitnet/core/security/auth_tokens.dart';
import 'package:profitnet/core/security/token_store.dart';
import 'package:profitnet/core/session/pending_phone_store.dart';
import 'package:profitnet/core/session/session_controller.dart';
import 'package:profitnet/core/session/session_progress_store.dart';
import 'package:profitnet/core/session/session_state.dart';
import 'package:profitnet/features/onboarding/di/onboarding_providers.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_repository.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_step.dart';

import 'fakes.dart';

class MockOnboardingRepository extends Mock implements OnboardingRepository {}

const AuthTokens testTokens = AuthTokens(
  accessToken: 'access',
  refreshToken: 'refresh',
);

/// Everything a controller or screen test needs: a mocked repository and
/// in-memory session storage, wired into Riverpod overrides.
final class Harness {
  Harness({LocationResult location = const LocationPermissionDenied()})
    : locationService = FakeLocationService(location);

  final MockOnboardingRepository repository = MockOnboardingRepository();
  final InMemoryTokenStore tokenStore = InMemoryTokenStore();
  final FailingProgressStore progressStore = FailingProgressStore();
  final InMemoryPendingPhoneStore pendingPhoneStore =
      InMemoryPendingPhoneStore();
  final RecordingLogger logger = RecordingLogger();
  final FakeLocationService locationService;
  final FakeLinkOpener linkOpener = FakeLinkOpener();

  List<Override> get overrides => <Override>[
    onboardingRepositoryProvider.overrideWithValue(repository),
    tokenStoreProvider.overrideWithValue(tokenStore),
    sessionProgressStoreProvider.overrideWithValue(progressStore),
    pendingPhoneStoreProvider.overrideWithValue(pendingPhoneStore),
    locationServiceProvider.overrideWithValue(locationService),
    appLoggerProvider.overrideWithValue(logger),
    linkOpenerProvider.overrideWithValue(linkOpener),
  ];

  late final ProviderContainer container = ProviderContainer.test(
    overrides: overrides,
  );

  SessionState get session => container.read(sessionControllerProvider);

  /// Puts the session in the state right after phone verification, at
  /// [step].
  Future<void> signInAt(OnboardingStep step, {String displayName = ''}) async {
    final SessionController controller = container.read(
      sessionControllerProvider.notifier,
    );
    await controller.signIn(
      tokens: testTokens,
      displayName: displayName,
      onboardingCompleted: false,
    );
    await controller.advanceTo(step.key);
  }
}

/// In-memory progress store whose writes can be made to fail, like a full
/// or corrupt database.
final class FailingProgressStore implements SessionProgressStore {
  final InMemorySessionProgressStore _store = InMemorySessionProgressStore();

  bool failWrites = false;

  @override
  Future<SessionProgress?> read() => _store.read();

  @override
  Future<void> write(SessionProgress progress) async {
    if (failWrites) {
      throw StateError('database is locked');
    }
    return _store.write(progress);
  }

  @override
  Future<void> clear() => _store.clear();
}
