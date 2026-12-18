import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:profitnet/app/app.dart';
import 'package:profitnet/bootstrap.dart';
import 'package:profitnet/core/database/drift_pending_phone_store.dart';
import 'package:profitnet/core/database/drift_session_progress_store.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/location/location_service.dart';
import 'package:profitnet/core/network/api_config.dart';
import 'package:profitnet/core/network/dio_provider.dart';
import 'package:profitnet/core/network/fake_api_interceptor.dart';
import 'package:profitnet/core/security/token_store.dart';
import 'package:profitnet/core/session/server_profile.dart';
import 'package:profitnet/core/session/session_controller.dart';
import 'package:profitnet/core/session/session_state.dart';
import 'package:profitnet/features/onboarding/presentation/welcome_screen.dart';

import '../support/broken_stores.dart';
import '../support/fakes.dart';
import '../support/fixtures.dart';
import '../support/test_app.dart';

/// A session controller whose restore fails in a way it promises never to.
final class _ExplodingSessionController extends SessionController {
  @override
  Future<void> restore({ServerProfileFetcher? fetchServerProfile}) async =>
      throw StateError('unexpected');
}

/// Start-up must reach `runApp` whatever restoring the session does (F-1,
/// F-14): `restoreSession` is exactly what `bootstrap()` awaits.
void main() {
  late RecordingLogger logger;

  setUp(() => logger = RecordingLogger());

  List<Override> overrides({
    required TokenStore tokens,
    List<Override> extra = const <Override>[],
  }) => <Override>[
    apiConfigProvider.overrideWithValue(
      const ApiConfig(baseUrl: 'https://api.invalid/v1', useFakeApi: true),
    ),
    fakeApiProvider.overrideWithValue(
      FakeApiInterceptor(loadFixture: loadSharedFixture),
    ),
    tokenStoreProvider.overrideWithValue(tokens),
    sessionProgressStoreProvider.overrideWithValue(BrokenProgressStore()),
    pendingPhoneStoreProvider.overrideWithValue(BrokenPendingPhoneStore()),
    locationServiceProvider.overrideWithValue(
      FakeLocationService(const LocationPermissionDenied()),
    ),
    appLoggerProvider.overrideWithValue(logger),
    ...extra,
  ];

  Future<ProviderContainer> start(
    WidgetTester tester,
    List<Override> overrides,
  ) async {
    tester.view
      ..physicalSize = smallPhone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer container = ProviderContainer(overrides: overrides);
    addTearDown(container.dispose);
    await tester.runAsync(() => restoreSession(container));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const ProfitNetApp(),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('unreadable secure storage and database: the app starts '
      'signed out on Welcome', (WidgetTester tester) async {
    final ProviderContainer container = await start(
      tester,
      overrides(tokens: BrokenTokenStore()),
    );

    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(
      container.read(sessionControllerProvider),
      const SessionState.signedOut(),
    );
    expect(logger.lines, contains(contains('session_restore_failed')));
  });

  testWidgets('a restore that throws anyway is logged and the app still '
      'starts', (WidgetTester tester) async {
    await start(
      tester,
      overrides(
        tokens: InMemoryTokenStore(),
        extra: <Override>[
          sessionControllerProvider.overrideWith(
            _ExplodingSessionController.new,
          ),
        ],
      ),
    );

    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(logger.lines, contains(contains('bootstrap_restore_failed')));
  });
}
