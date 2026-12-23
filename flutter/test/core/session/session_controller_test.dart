import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:profitnet/core/database/app_database.dart';
import 'package:profitnet/core/database/drift_pending_phone_store.dart';
import 'package:profitnet/core/database/drift_session_progress_store.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/security/auth_tokens.dart';
import 'package:profitnet/core/security/token_store.dart';
import 'package:profitnet/core/session/onboarding_step_key.dart';
import 'package:profitnet/core/session/pending_phone_store.dart';
import 'package:profitnet/core/session/resume_phone.dart';
import 'package:profitnet/core/session/server_profile.dart';
import 'package:profitnet/core/session/session_controller.dart';
import 'package:profitnet/core/session/session_progress_store.dart';
import 'package:profitnet/core/session/session_state.dart';

import '../../support/broken_stores.dart';

const AuthTokens _tokens = AuthTokens(accessToken: 'a', refreshToken: 'r');
const String _phone = '+40712345678';

void main() {
  group('DriftSessionProgressStore', () {
    late AppDatabase database;
    late DriftSessionProgressStore store;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      store = DriftSessionProgressStore(database);
    });
    tearDown(() => database.close());

    test('is empty at first', () async {
      expect(await store.read(), isNull);
    });

    test('round-trips every step and the completed state', () async {
      for (final OnboardingStepKey? step in <OnboardingStepKey?>[
        'consents',
        'interests',
        onboardingNotStarted,
        null,
      ]) {
        final SessionProgress progress = SessionProgress(
          displayName: 'Ioana',
          pendingStep: step,
        );
        await store.write(progress);
        expect(await store.read(), progress);
      }
    });

    test('keeps a single row and can be cleared', () async {
      await store.write(const SessionProgress(displayName: 'A'));
      await store.write(const SessionProgress(displayName: 'B'));
      expect(
        await database.select(database.onboardingProgress).get(),
        hasLength(1),
      );
      await store.clear();
      expect(await store.read(), isNull);
    });
  });

  group('DriftPendingPhoneStore', () {
    late AppDatabase database;
    late DriftPendingPhoneStore store;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      store = DriftPendingPhoneStore(database);
    });
    tearDown(() => database.close());

    test('round-trips, keeps a single row and can be cleared', () async {
      expect(await store.read(), isNull);
      final DateTime savedAt = DateTime.utc(2026, 12, 16, 9, 30);
      await store.save('+40700000000', savedAt);
      await store.save(_phone, savedAt);
      final SavedPhone? saved = await store.read();
      expect(saved?.phone, _phone);
      expect(saved?.savedAt.isAtSameMomentAs(savedAt), isTrue);
      expect(await database.select(database.pendingPhones).get(), hasLength(1));
      expect(saved.toString(), isNot(contains('712')));
      await store.clear();
      expect(await store.read(), isNull);
    });
  });

  group('AppDatabase schema', () {
    test('a version 1 database is migrated: the table is added, the '
        'progress row kept', () async {
      final AppDatabase upgraded = AppDatabase(
        NativeDatabase.memory(
          setup: (database) {
            database
              ..execute(
                'CREATE TABLE onboarding_progress (id INTEGER NOT NULL, '
                'pending_step TEXT NULL, display_name TEXT NOT NULL '
                "DEFAULT '', updated_at TEXT NOT NULL, PRIMARY KEY (id))",
              )
              ..execute(
                'INSERT INTO onboarding_progress VALUES '
                "(1, 'name', 'Ioana', '2026-12-01T10:00:00.000Z')",
              )
              ..execute('PRAGMA user_version = 1');
          },
        ),
      );
      addTearDown(upgraded.close);

      expect(
        await DriftSessionProgressStore(upgraded).read(),
        const SessionProgress(displayName: 'Ioana', pendingStep: 'name'),
      );
      final DriftPendingPhoneStore phones = DriftPendingPhoneStore(upgraded);
      await phones.save(_phone, DateTime.utc(2026, 12, 16));
      expect((await phones.read())?.phone, _phone);
    });
  });

  group('SecureTokenStore (F-4)', () {
    late InMemorySecureKeyValueStore storage;
    late SecureTokenStore store;

    setUp(() {
      storage = InMemorySecureKeyValueStore();
      store = SecureTokenStore(storage);
    });

    test(
      'the pair and its expiry are written as one value under one key',
      () async {
        final AuthTokens tokens = AuthTokens(
          accessToken: 'a',
          refreshToken: 'r',
          accessTokenExpiresAt: DateTime.utc(2026, 12, 16, 10),
        );
        await store.write(tokens);
        expect(storage.values.keys, <String>[SecureTokenStore.sessionKey]);
        expect(
          jsonDecode(storage.values[SecureTokenStore.sessionKey]!),
          <String, Object?>{
            'accessToken': 'a',
            'refreshToken': 'r',
            'accessTokenExpiresAt': '2026-12-16T10:00:00.000Z',
          },
        );
        expect(await store.read(), tokens);
        await store.clear();
        expect(storage.values, isEmpty);
        expect(await store.read(), isNull);
      },
    );

    test('the old two-key format is migrated on first read', () async {
      storage.values
        ..[SecureTokenStore.legacyAccessKey] = 'old-a'
        ..[SecureTokenStore.legacyRefreshKey] = 'old-r';

      expect(
        await store.read(),
        const AuthTokens(accessToken: 'old-a', refreshToken: 'old-r'),
      );
      expect(storage.values.keys, <String>[SecureTokenStore.sessionKey]);
      expect(
        await store.read(),
        const AuthTokens(accessToken: 'old-a', refreshToken: 'old-r'),
      );
    });

    test('half of an old pair is no session', () async {
      storage.values[SecureTokenStore.legacyAccessKey] = 'old-a';
      expect(await store.read(), isNull);
    });

    test('a failed write leaves the previous pair whole (F-4)', () async {
      final FlakySecureKeyValueStore flaky = FlakySecureKeyValueStore();
      final SecureTokenStore flakyStore = SecureTokenStore(flaky);
      const AuthTokens old = AuthTokens(accessToken: 'a1', refreshToken: 'r1');
      await flakyStore.write(old);
      final int writesBefore = flaky.writes;

      flaky.failWrites = true;
      await expectLater(
        flakyStore.write(
          const AuthTokens(accessToken: 'a2', refreshToken: 'r2'),
        ),
        throwsStateError,
      );

      // One write per save: there is no moment with a new access token
      // next to the old refresh token.
      expect(flaky.writes - writesBefore, 1);
      flaky.failWrites = false;
      expect(await flakyStore.read(), old);
    });

    test('a failing secure storage read is reported, not hidden as "no '
        'session"', () async {
      final FlakySecureKeyValueStore flaky = FlakySecureKeyValueStore()
        ..failReads = true;
      // SessionController.restore() catches this and signs out (F-1).
      await expectLater(SecureTokenStore(flaky).read(), throwsStateError);
    });

    test('an unparseable expiry keeps the pair, without an expiry', () async {
      storage.values[SecureTokenStore.sessionKey] = '{"accessToken":"a","refreshToken":"r","accessTokenExpiresAt":"soon"}';
      expect(
        await store.read(),
        const AuthTokens(accessToken: 'a', refreshToken: 'r'),
      );
    });

    test('an unreadable value is no session', () async {
      for (final String value in <String>[
        'not json',
        '[]',
        '{"accessToken":"a"}',
        '{"accessToken":"","refreshToken":"r"}',
      ]) {
        storage.values[SecureTokenStore.sessionKey] = value;
        expect(await store.read(), isNull, reason: value);
      }
    });
  });

  group('SessionController', () {
    late AppDatabase database;
    late InMemoryTokenStore tokenStore;
    late RecordingLogger logger;

    /// A new container on the same storage simulates an app restart.
    ProviderContainer launch({TokenStore? tokens}) => ProviderContainer.test(
      overrides: [
        tokenStoreProvider.overrideWithValue(tokens ?? tokenStore),
        appDatabaseProvider.overrideWithValue(database),
        appLoggerProvider.overrideWithValue(logger),
      ],
    );

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      tokenStore = InMemoryTokenStore();
      logger = RecordingLogger();
    });
    tearDown(() => database.close());

    test('starts signed out', () async {
      final ProviderContainer container = launch();
      await container.read(sessionControllerProvider.notifier).restore();
      expect(
        container.read(sessionControllerProvider),
        const SessionState.signedOut(),
      );
      expect(container.read(resumePhoneProvider), isNull);
    });

    test(
      'a new user starts onboarding at the beginning; tokens are stored',
      () async {
        final ProviderContainer container = launch();
        await container
            .read(sessionControllerProvider.notifier)
            .signIn(
              tokens: _tokens,
              displayName: '',
              onboardingCompleted: false,
            );
        expect(
          container.read(sessionControllerProvider),
          const SessionState.signedIn(
            displayName: '',
            pendingStep: onboardingNotStarted,
          ),
        );
        expect(await tokenStore.read(), _tokens);
      },
    );

    test('a returning user goes straight to Home', () async {
      final ProviderContainer container = launch();
      await container
          .read(sessionControllerProvider.notifier)
          .signIn(
            tokens: _tokens,
            displayName: 'Ioana',
            onboardingCompleted: true,
          );
      expect(
        container.read(sessionControllerProvider),
        const SessionState.signedIn(displayName: 'Ioana'),
      );
    });

    test(
      'the flow resumes at the saved step after the app is killed',
      () async {
        final SessionController first = launch().read(
          sessionControllerProvider.notifier,
        );
        await first.signIn(
          tokens: _tokens,
          displayName: '',
          onboardingCompleted: false,
        );
        await first.advanceTo('name');
        await first.advanceTo('location', displayName: 'Ioana');

        final ProviderContainer relaunched = launch();
        await relaunched.read(sessionControllerProvider.notifier).restore();
        expect(
          relaunched.read(sessionControllerProvider),
          const SessionState.signedIn(
            displayName: 'Ioana',
            pendingStep: 'location',
          ),
        );

        await relaunched
            .read(sessionControllerProvider.notifier)
            .completeOnboarding();
        final ProviderContainer third = launch();
        await third.read(sessionControllerProvider.notifier).restore();
        expect(
          third.read(sessionControllerProvider),
          const SessionState.signedIn(displayName: 'Ioana'),
        );
      },
    );

    test('signing out clears tokens and progress', () async {
      final ProviderContainer container = launch();
      final SessionController controller = container.read(
        sessionControllerProvider.notifier,
      );
      await controller.signIn(
        tokens: _tokens,
        displayName: 'Ioana',
        onboardingCompleted: true,
      );
      await controller.signOut();

      expect(
        container.read(sessionControllerProvider),
        const SessionState.signedOut(),
      );
      expect(await tokenStore.read(), isNull);
      expect(await DriftSessionProgressStore(database).read(), isNull);
    });

    test('progress without tokens is discarded', () async {
      await DriftSessionProgressStore(database)
          .write(const SessionProgress(displayName: 'Ioana'));
      final ProviderContainer container = launch();
      await container.read(sessionControllerProvider.notifier).restore();
      expect(
        container.read(sessionControllerProvider),
        const SessionState.signedOut(),
      );
      expect(await DriftSessionProgressStore(database).read(), isNull);
    });

    test('step changes are ignored when signed out', () async {
      final ProviderContainer container = launch();
      await container
          .read(sessionControllerProvider.notifier)
          .advanceTo('name');
      expect(
        container.read(sessionControllerProvider),
        const SessionState.signedOut(),
      );
    });

    group('reconciliation with GET /me (spec 7.5, X-9)', () {
      Future<ServerProfile> onboarded() async =>
          const ServerProfile(displayName: 'Ioana', onboardingCompleted: true);

      test('tokens without local progress restart onboarding', () async {
        await tokenStore.write(_tokens);
        final ProviderContainer container = launch();
        await container.read(sessionControllerProvider.notifier).restore();
        expect(
          container.read(sessionControllerProvider),
          const SessionState.signedIn(
            displayName: '',
            pendingStep: onboardingNotStarted,
          ),
        );
        expect(await tokenStore.read(), _tokens);
      });

      test('tokens without local progress, but onboarded on the server: '
          'Home, and the completion is saved', () async {
        await tokenStore.write(_tokens);
        final ProviderContainer container = launch();
        await container
            .read(sessionControllerProvider.notifier)
            .restore(fetchServerProfile: onboarded);
        const SessionState home = SessionState.signedIn(displayName: 'Ioana');
        expect(container.read(sessionControllerProvider), home);
        expect(
          await DriftSessionProgressStore(database).read(),
          const SessionProgress(displayName: 'Ioana'),
        );
        expect(logger.lines, contains(contains('session_reconciled')));
      });

      test('an unfinished local step is completed from the server', () async {
        final SessionController first = launch().read(
          sessionControllerProvider.notifier,
        );
        await first.signIn(
          tokens: _tokens,
          displayName: '',
          onboardingCompleted: false,
        );
        await first.advanceTo('interests', displayName: 'Ioana');

        final ProviderContainer relaunched = launch();
        await relaunched
            .read(sessionControllerProvider.notifier)
            .restore(fetchServerProfile: onboarded);
        expect(
          relaunched.read(sessionControllerProvider),
          const SessionState.signedIn(displayName: 'Ioana'),
        );
      });

      test(
        'the server is not asked when the local step is completed',
        () async {
          await launch()
              .read(sessionControllerProvider.notifier)
              .signIn(
                tokens: _tokens,
                displayName: 'Ioana',
                onboardingCompleted: true,
              );
          int calls = 0;
          await launch()
              .read(sessionControllerProvider.notifier)
              .restore(
                fetchServerProfile: () async {
                  calls++;
                  return onboarded();
                },
              );
          expect(calls, 0);
        },
      );

      test('the local step stands when the server says "not done" or '
          'fails', () async {
        await launch()
            .read(sessionControllerProvider.notifier)
            .signIn(
              tokens: _tokens,
              displayName: '',
              onboardingCompleted: false,
            );
        const SessionState consents = SessionState.signedIn(
          displayName: '',
          pendingStep: onboardingNotStarted,
        );
        for (final ServerProfileFetcher fetcher in <ServerProfileFetcher>[
          () async =>
              const ServerProfile(displayName: 'X', onboardingCompleted: false),
          () async => throw StateError('offline'),
        ]) {
          final ProviderContainer container = launch();
          await container
              .read(sessionControllerProvider.notifier)
              .restore(fetchServerProfile: fetcher);
          expect(container.read(sessionControllerProvider), consents);
        }
        expect(
          logger.lines,
          contains(
            'warning session_reconciliation_failed operation=GET /me '
            'error=StateError',
          ),
        );
      });

      test('a server slower than 5 s is not waited for', () {
        fakeAsync((FakeAsync async) {
          final ProviderContainer container = ProviderContainer.test(
            overrides: [
              tokenStoreProvider.overrideWithValue(InMemoryTokenStore(_tokens)),
              sessionProgressStoreProvider.overrideWithValue(
                InMemorySessionProgressStore(),
              ),
              pendingPhoneStoreProvider.overrideWithValue(
                InMemoryPendingPhoneStore(),
              ),
              appLoggerProvider.overrideWithValue(logger),
            ],
          );
          final Completer<ServerProfile> never = Completer<ServerProfile>();
          bool restored = false;
          unawaited(
            container
                .read(sessionControllerProvider.notifier)
                .restore(fetchServerProfile: () => never.future)
                .then((_) => restored = true),
          );
          async.elapse(const Duration(seconds: 4));
          expect(restored, isFalse);
          async.elapse(const Duration(seconds: 2));
          expect(restored, isTrue);
          expect(
            container.read(sessionControllerProvider),
            const SessionState.signedIn(
              displayName: '',
              pendingStep: onboardingNotStarted,
            ),
          );
          expect(logger.lines.last, contains('error=TimeoutException'));
        });
      });
    });

    group('restore() never throws (F-1)', () {
      test(
        'an unreadable and unclearable token store ends signed out',
        () async {
          final ProviderContainer container = launch(
            tokens: BrokenTokenStore(),
          );
          await container.read(sessionControllerProvider.notifier).restore();
          expect(
            container.read(sessionControllerProvider),
            const SessionState.signedOut(),
          );
          expect(logger.lines, <Matcher>[
            contains('session_restore_failed'),
            contains('secure_storage_clear_failed'),
          ]);
        },
      );

      test('a broken database does not cost the session', () {
        fakeAsync((FakeAsync async) {
          final ProviderContainer container = ProviderContainer.test(
            overrides: [
              tokenStoreProvider.overrideWithValue(InMemoryTokenStore(_tokens)),
              sessionProgressStoreProvider.overrideWithValue(
                BrokenProgressStore(),
              ),
              pendingPhoneStoreProvider.overrideWithValue(
                BrokenPendingPhoneStore(),
              ),
              appLoggerProvider.overrideWithValue(logger),
            ],
          );
          bool restored = false;
          unawaited(
            container
                .read(sessionControllerProvider.notifier)
                .restore()
                .then((_) => restored = true),
          );
          async.flushMicrotasks();
          expect(restored, isTrue);
          expect(
            container.read(sessionControllerProvider),
            const SessionState.signedIn(
              displayName: '',
              pendingStep: onboardingNotStarted,
            ),
          );
          expect(logger.lines, <Matcher>[
            contains('pending_phone_clear_failed'),
            contains('progress_read_failed'),
          ]);
        });
      });

      test('signOut() never throws and always ends signed out', () async {
        final ProviderContainer container = launch(tokens: BrokenTokenStore());
        await container.read(sessionControllerProvider.notifier).signOut();
        expect(
          container.read(sessionControllerProvider),
          const SessionState.signedOut(),
        );
      });
    });

    group('saved phone number (spec 7.5, X-12/X-13)', () {
      final DateTime now = DateTime.utc(2026, 12, 16, 12);

      Future<ProviderContainer> relaunchAt(DateTime at) =>
          withClock(Clock.fixed(at), () async {
            final ProviderContainer container = launch();
            await container.read(sessionControllerProvider.notifier).restore();
            return container;
          });

      test(
        'a number saved without signing in is offered for 24 hours',
        () async {
          await withClock(
            Clock.fixed(now),
            () => launch()
                .read(sessionControllerProvider.notifier)
                .rememberPhone(_phone),
          );

          final ProviderContainer soon = await relaunchAt(
            now.add(const Duration(hours: 23, minutes: 59)),
          );
          expect(soon.read(resumePhoneProvider), _phone);
          expect(
            soon.read(sessionControllerProvider),
            const SessionState.signedOut(),
          );
        },
      );

      test('an older number is deleted at start-up', () async {
        await DriftPendingPhoneStore(database).save(_phone, now);

        final ProviderContainer later = await relaunchAt(
          now.add(const Duration(hours: 24, seconds: 1)),
        );
        expect(later.read(resumePhoneProvider), isNull);
        expect(await DriftPendingPhoneStore(database).read(), isNull);
      });

      test('the number is deleted as soon as the code is verified', () async {
        final ProviderContainer container = launch();
        final SessionController controller = container.read(
          sessionControllerProvider.notifier,
        );
        await controller.rememberPhone(_phone);
        container.read(resumePhoneProvider.notifier).set(_phone);

        await controller.signIn(
          tokens: _tokens,
          displayName: '',
          onboardingCompleted: false,
        );

        expect(await DriftPendingPhoneStore(database).read(), isNull);
        expect(container.read(resumePhoneProvider), isNull);
      });

      test('a leftover number next to a session is deleted', () async {
        await tokenStore.write(_tokens);
        await DriftPendingPhoneStore(database).save(_phone, now);
        final ProviderContainer container = await relaunchAt(now);
        expect(container.read(sessionControllerProvider), isA<SignedIn>());
        expect(container.read(resumePhoneProvider), isNull);
        expect(await DriftPendingPhoneStore(database).read(), isNull);
      });

      test('failing to remember the number is logged, not thrown', () async {
        final ProviderContainer container = ProviderContainer.test(
          overrides: [
            pendingPhoneStoreProvider.overrideWithValue(
              BrokenPendingPhoneStore(),
            ),
            appLoggerProvider.overrideWithValue(logger),
          ],
        );
        await container
            .read(sessionControllerProvider.notifier)
            .rememberPhone(_phone);
        expect(logger.lines.single, contains('pending_phone_save_failed'));
        expect(logger.lines.single, isNot(contains('712')));
      });
    });
  });
}
