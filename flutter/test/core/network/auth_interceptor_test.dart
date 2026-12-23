import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/error/app_error.dart';
import 'package:profitnet/core/error/app_error_mapper.dart';
import 'package:profitnet/core/network/api_config.dart';
import 'package:profitnet/core/network/auth_interceptor.dart';
import 'package:profitnet/core/network/dio_provider.dart';
import 'package:profitnet/core/security/auth_tokens.dart';
import 'package:profitnet/core/security/session_tokens.dart';
import 'package:profitnet/core/security/token_store.dart';

import '../../support/fakes.dart';
import '../../support/fixtures.dart';

const AuthTokens _stale = AuthTokens(
  accessToken: 'stale-access',
  refreshToken: 'refresh-1',
);

/// Token pair returned by the `auth_refresh.200.json` fixture.
const String _freshAccess = 'fixture.access.token.2';
const String _freshRefresh = 'fixture-refresh-token-2';

const Map<String, dynamic> _unauthorized = <String, dynamic>{
  'type': 'about:blank',
  'title': 'Unauthorized',
  'status': 401,
  'code': 'UNAUTHENTICATED',
};

const Map<String, dynamic> _refreshInvalid = <String, dynamic>{
  'type': 'about:blank',
  'title': 'Unauthorized',
  'status': 401,
  'code': 'REFRESH_TOKEN_INVALID',
};

String? _bearer(RequestOptions options) =>
    options.headers['Authorization'] as String?;

Matcher _pair(String access, String refresh) => isA<AuthTokens>()
    .having((AuthTokens t) => t.accessToken, 'accessToken', access)
    .having((AuthTokens t) => t.refreshToken, 'refreshToken', refresh);

void main() {
  late InMemoryTokenStore tokenStore;
  late SessionTokens session;
  late RecordingLogger logger;
  late int sessionExpiredCalls;

  /// Builds the real API client (headers, auth, retry interceptors and a
  /// separate refresh client) on top of scripted adapters. Retries wait
  /// for nothing.
  ({Dio dio, ScriptedHttpAdapter api, ScriptedHttpAdapter refresh}) build({
    required Future<ScriptedResponse> Function(RequestOptions) api,
    Future<ScriptedResponse> Function(RequestOptions)? refresh,
    String language = 'ro',
  }) {
    final ScriptedHttpAdapter apiAdapter = ScriptedHttpAdapter(api);
    final ScriptedHttpAdapter refreshAdapter = ScriptedHttpAdapter(
      refresh ??
          (RequestOptions _) async =>
              ScriptedResponse(200, fixtureObject('auth_refresh.200.json')),
    );
    final Dio dio = createApiClient(
      config: const ApiConfig(baseUrl: 'https://api.test/v1'),
      session: session,
      onSessionExpired: () async => sessionExpiredCalls++,
      language: () => language,
      refreshAdapter: refreshAdapter,
      retryDelays: const <Duration>[Duration.zero, Duration.zero],
    )..httpClientAdapter = apiAdapter;
    addTearDown(dio.close);
    return (dio: dio, api: apiAdapter, refresh: refreshAdapter);
  }

  /// A backend that only accepts [_freshAccess].
  Future<ScriptedResponse> acceptFreshTokenOnly(RequestOptions options) async =>
      _bearer(options) == 'Bearer $_freshAccess'
      ? ScriptedResponse(200, <String, dynamic>{'path': options.path})
      : const ScriptedResponse(401, _unauthorized);

  Future<Object?> failureOf(Future<Object?> request) async {
    try {
      await request;
    } on DioException catch (error) {
      return error;
    }
    fail('the request should have failed');
  }

  setUp(() {
    tokenStore = InMemoryTokenStore(_stale);
    logger = RecordingLogger();
    session = SessionTokens(store: tokenStore, logger: logger);
    sessionExpiredCalls = 0;
  });

  test('attaches the access token to authenticated requests', () async {
    final client = build(
      api: (RequestOptions _) async => const ScriptedResponse(200),
    );
    await client.dio.get<dynamic>('/me');
    expect(_bearer(client.api.requests.single), 'Bearer stale-access');
  });

  test('does not attach the token to public endpoints', () async {
    final client = build(
      api: (RequestOptions _) async => const ScriptedResponse(200),
    );
    await client.dio.get<dynamic>(
      '/categories',
      options: AuthInterceptor.public(),
    );
    expect(_bearer(client.api.requests.single), isNull);
  });

  test('401 -> one refresh -> the request is retried once with the new '
      'token', () async {
    final client = build(api: acceptFreshTokenOnly);

    final Response<dynamic> response = await client.dio.get<dynamic>('/me');

    expect(response.statusCode, 200);
    expect(client.api.authorizations, <String>[
      'Bearer stale-access',
      'Bearer $_freshAccess',
    ]);
    expect(client.refresh.requests, hasLength(1));
    expect(client.refresh.requests.single.path, '/auth/refresh');
    expect(client.refresh.requests.single.data, <String, String>{
      'refreshToken': 'refresh-1',
    });
    expect(_bearer(client.refresh.requests.single), isNull);
    // The rotated pair is persisted, with its expiry.
    final AuthTokens? stored = await tokenStore.read();
    expect(stored, _pair(_freshAccess, _freshRefresh));
    expect(stored!.accessTokenExpiresAt, isNotNull);
    expect(sessionExpiredCalls, 0);
    expect(logger.lines, contains(contains('token_refresh_succeeded')));
  });

  test('the request body is preserved on the retry', () async {
    final client = build(api: acceptFreshTokenOnly);
    await client.dio.patch<dynamic>(
      '/me',
      data: <String, dynamic>{'displayName': 'Ioana'},
    );
    expect(client.api.requests, hasLength(2));
    expect(client.api.requests.last.method, 'PATCH');
    expect(client.api.requests.last.data, <String, dynamic>{
      'displayName': 'Ioana',
    });
  });

  test('concurrent 401s share a single refresh', () async {
    final Completer<void> releaseRefresh = Completer<void>();
    final client = build(
      api: acceptFreshTokenOnly,
      refresh: (RequestOptions _) async {
        await releaseRefresh.future;
        return ScriptedResponse(200, fixtureObject('auth_refresh.200.json'));
      },
    );

    final Future<List<Response<dynamic>>> all = Future.wait(
      <Future<Response<dynamic>>>[
        client.dio.get<dynamic>('/me'),
        client.dio.get<dynamic>('/me/consents'),
        client.dio.patch<dynamic>('/me', data: <String, dynamic>{}),
        client.dio.post<dynamic>('/auth/logout'),
      ],
    );
    // Let every request fail with 401 and queue up behind the refresh.
    await pumpEventQueue();
    expect(client.api.requests, hasLength(4));
    releaseRefresh.complete();

    final List<Response<dynamic>> responses = await all;
    expect(
      responses.map((Response<dynamic> r) => r.statusCode),
      everyElement(200),
    );
    expect(client.refresh.requests, hasLength(1));
    // 4 originals + 4 retries, each path retried exactly once.
    expect(client.api.requests, hasLength(8));
    for (final String path in <String>['/me/consents', '/auth/logout']) {
      expect(client.api.requestsTo(path), hasLength(2));
    }
    expect(sessionExpiredCalls, 0);
  });

  test('a request that failed with an already replaced token is retried '
      'without another refresh', () async {
    final Completer<void> releaseSlow = Completer<void>();
    final client = build(
      api: (RequestOptions options) async {
        if (options.path == '/slow' &&
            _bearer(options) == 'Bearer stale-access') {
          await releaseSlow.future;
        }
        return acceptFreshTokenOnly(options);
      },
    );

    final Future<Response<dynamic>> slow = client.dio.get<dynamic>('/slow');
    await client.dio.get<dynamic>('/me'); // refreshes
    expect(client.refresh.requests, hasLength(1));
    releaseSlow.complete(); // now /slow gets its 401 with the old token

    expect((await slow).statusCode, 200);
    expect(client.refresh.requests, hasLength(1));
  });

  test('a second 401 after a successful refresh clears the session '
      '(spec 7.1)', () async {
    final client = build(
      api: (RequestOptions _) async =>
          const ScriptedResponse(401, _unauthorized),
    );

    final Object? failure = await failureOf(client.dio.get<dynamic>('/me'));

    expect(
      AppErrorMapper.fromObject(failure!),
      const AppError.sessionExpired(),
    );
    // Retried once with the new token, not refreshed a second time.
    expect(client.api.requests, hasLength(2));
    expect(client.refresh.requests, hasLength(1));
    expect(await tokenStore.read(), isNull);
    expect(sessionExpiredCalls, 1);
  });

  group('refresh rejected (400/401/403) clears the session', () {
    for (final int status in <int>[400, 401, 403]) {
      test('$status', () async {
        final client = build(
          api: acceptFreshTokenOnly,
          refresh: (RequestOptions _) async =>
              ScriptedResponse(status, _refreshInvalid),
        );

        final Object? failure = await failureOf(client.dio.get<dynamic>('/me'));

        expect(
          AppErrorMapper.fromObject(failure!),
          const AppError.sessionExpired(),
        );
        expect(await tokenStore.read(), isNull);
        expect(sessionExpiredCalls, 1);
        // The original request is not retried, the refresh not repeated.
        expect(client.api.requests, hasLength(1));
        expect(client.refresh.requests, hasLength(1));
        expect(
          logger.lines,
          contains(
            'warning token_refresh_rejected operation=/auth/refresh '
            'status=$status',
          ),
        );
      });
    }
  });

  test('concurrent requests after a rejected refresh expire the session '
      'once', () async {
    final client = build(
      api: acceptFreshTokenOnly,
      refresh: (RequestOptions _) async =>
          const ScriptedResponse(400, _refreshInvalid),
    );

    final List<Object?> results = await Future.wait(<Future<Object?>>[
      for (final String path in <String>['/me', '/me/consents', '/x'])
        client.dio
            .get<dynamic>(path)
            .then<Object?>(
              (Response<dynamic> r) => r,
              onError: (Object error) => error,
            ),
    ]);

    expect(results, everyElement(isA<DioException>()));
    expect(client.refresh.requests, hasLength(1));
    expect(sessionExpiredCalls, 1);
    expect(await tokenStore.read(), isNull);
  });

  group('a transient refresh failure keeps the session (X-2)', () {
    test('503: the request fails with the server error', () async {
      final client = build(
        api: acceptFreshTokenOnly,
        refresh: (RequestOptions _) async => const ScriptedResponse(503),
      );

      final Object? failure = await failureOf(client.dio.get<dynamic>('/me'));

      expect(AppErrorMapper.fromObject(failure!).status, 503);
      expect(await tokenStore.read(), _stale);
      expect(sessionExpiredCalls, 0);
      // The refresh call itself is retried twice (it is idempotent).
      expect(client.refresh.requests, hasLength(3));
      expect(client.api.requests, hasLength(1));
      expect(logger.lines, contains(contains('token_refresh_failed')));
    });

    test('429: the request fails rate-limited', () async {
      final client = build(
        api: acceptFreshTokenOnly,
        refresh: (RequestOptions _) async => ScriptedResponse(
          429,
          fixtureObject('problem_rate_limited.429.json'),
          const <String, List<String>>{
            'retry-after': <String>['30'],
          },
        ),
      );

      final Object? failure = await failureOf(client.dio.get<dynamic>('/me'));

      final AppError error = AppErrorMapper.fromObject(failure!);
      expect(error.isRateLimited, isTrue);
      expect(error.retryAfterSeconds, 30);
      expect(await tokenStore.read(), _stale);
      expect(sessionExpiredCalls, 0);
      expect(client.refresh.requests, hasLength(1));
    });

    test('offline: the request fails with a network error', () async {
      final client = build(
        api: acceptFreshTokenOnly,
        refresh: (RequestOptions options) async => throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        ),
      );

      final Object? failure = await failureOf(client.dio.get<dynamic>('/me'));

      expect(AppErrorMapper.fromObject(failure!), const AppError.network());
      expect(await tokenStore.read(), _stale);
      expect(sessionExpiredCalls, 0);
    });

    test('a 2xx without usable tokens', () async {
      final client = build(
        api: acceptFreshTokenOnly,
        refresh: (RequestOptions _) async =>
            const ScriptedResponse(200, <String, dynamic>{'accessToken': ''}),
      );

      final Object? failure = await failureOf(client.dio.get<dynamic>('/me'));

      expect(AppErrorMapper.fromObject(failure!).code, AppErrorCode.unknown);
      expect(await tokenStore.read(), _stale);
      expect(sessionExpiredCalls, 0);
    });

    test('an unreadable error page (captive portal)', () async {
      final client = build(
        api: acceptFreshTokenOnly,
        refresh: (RequestOptions _) async =>
            const ScriptedResponse(502, '<html>Login to Wi-Fi</html>'),
      );

      await failureOf(client.dio.get<dynamic>('/me'));

      expect(await tokenStore.read(), _stale);
      expect(sessionExpiredCalls, 0);
    });
  });

  test('logout during an in-flight refresh does not restore the tokens '
      '(X-3)', () async {
    final Completer<void> releaseRefresh = Completer<void>();
    final client = build(
      api: acceptFreshTokenOnly,
      refresh: (RequestOptions _) async {
        await releaseRefresh.future;
        return ScriptedResponse(200, fixtureObject('auth_refresh.200.json'));
      },
    );

    final Future<Object?> request = failureOf(client.dio.get<dynamic>('/me'));
    await pumpEventQueue();
    expect(client.refresh.requests, hasLength(1));

    await session.clear(); // the user logs out meanwhile
    releaseRefresh.complete();

    final Object? failure = await request;
    expect(
      AppErrorMapper.fromObject(failure!),
      const AppError.sessionExpired(),
    );
    expect(await tokenStore.read(), isNull);
    expect(logger.lines, contains(contains('token_refresh_discarded')));
    // Not retried with the discarded token.
    expect(client.api.requests, hasLength(1));
  });

  group('proactive refresh (spec 7.1, X-10)', () {
    AuthTokens expiringIn(Duration duration) => AuthTokens(
      accessToken: _stale.accessToken,
      refreshToken: _stale.refreshToken,
      accessTokenExpiresAt: DateTime.now().toUtc().add(duration),
    );

    test('a token expiring within 60 s is refreshed before the request', () async {
      await tokenStore.write(expiringIn(const Duration(seconds: 30)));
      final client = build(api: acceptFreshTokenOnly);

      final Response<dynamic> response = await client.dio.get<dynamic>('/me');

      expect(response.statusCode, 200);
      expect(client.refresh.requests, hasLength(1));
      // No failed round trip: the first request already carries the new token.
      expect(client.api.authorizations, <String>['Bearer $_freshAccess']);
      expect(await tokenStore.read(), _pair(_freshAccess, _freshRefresh));
    });

    test('an already expired token is refreshed too', () async {
      await tokenStore.write(expiringIn(const Duration(seconds: -5)));
      final client = build(api: acceptFreshTokenOnly);
      await client.dio.get<dynamic>('/me');
      expect(client.api.authorizations, <String>['Bearer $_freshAccess']);
    });

    test('a token valid for longer is used as it is', () async {
      await tokenStore.write(expiringIn(const Duration(minutes: 5)));
      final client = build(
        api: (RequestOptions _) async => const ScriptedResponse(200),
      );
      await client.dio.get<dynamic>('/me');
      expect(client.refresh.requests, isEmpty);
      expect(client.api.authorizations, <String>['Bearer stale-access']);
    });

    test('without a known expiry nothing is refreshed up front', () async {
      final client = build(
        api: (RequestOptions _) async => const ScriptedResponse(200),
      );
      await client.dio.get<dynamic>('/me');
      expect(client.refresh.requests, isEmpty);
    });

    test(
      'a transient failure sends the request with the current token',
      () async {
        await tokenStore.write(expiringIn(const Duration(seconds: 30)));
        final client = build(
          api: (RequestOptions _) async => const ScriptedResponse(200),
          refresh: (RequestOptions _) async => const ScriptedResponse(503),
        );

        final Response<dynamic> response = await client.dio.get<dynamic>('/me');

        expect(response.statusCode, 200);
        expect(client.api.authorizations, <String>['Bearer stale-access']);
        expect(sessionExpiredCalls, 0);
      },
    );

    test('a rejected proactive refresh ends the session without sending '
        'the request', () async {
      await tokenStore.write(expiringIn(const Duration(seconds: 30)));
      final client = build(
        api: (RequestOptions _) async => const ScriptedResponse(200),
        refresh: (RequestOptions _) async =>
            const ScriptedResponse(401, _refreshInvalid),
      );

      final Object? failure = await failureOf(client.dio.get<dynamic>('/me'));

      expect(
        AppErrorMapper.fromObject(failure!),
        const AppError.sessionExpired(),
      );
      expect(client.api.requests, isEmpty);
      expect(await tokenStore.read(), isNull);
      expect(sessionExpiredCalls, 1);
    });
  });

  group('common headers (spec 7.2)', () {
    test('Accept-Language carries the app language on every request', () async {
      final client = build(
        api: (RequestOptions _) async => const ScriptedResponse(200),
        language: 'en',
      );
      await client.dio.get<dynamic>('/me');
      await client.dio.get<dynamic>(
        '/categories',
        options: AuthInterceptor.public(),
      );
      expect(
        client.api.requests.map(
          (RequestOptions r) => r.headers['Accept-Language'],
        ),
        everyElement('en'),
      );
    });

    test('Idempotency-Key: a fresh UUID on POST, PUT and PATCH, none on '
        'GET', () async {
      final client = build(
        api: (RequestOptions _) async => const ScriptedResponse(200),
      );
      await client.dio.get<dynamic>('/me');
      await client.dio.post<dynamic>('/auth/logout');
      await client.dio.post<dynamic>('/auth/logout');
      await client.dio.put<dynamic>('/me/consents', data: <Object?>[]);
      await client.dio.patch<dynamic>('/me', data: <String, Object?>{});

      final List<String?> keys = client.api.idempotencyKeys;
      expect(keys.first, isNull);
      final List<String> mutating = keys.skip(1).cast<String>().toList();
      final RegExp uuid = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      expect(mutating, everyElement(matches(uuid)));
      expect(mutating.toSet(), hasLength(4));
    });

    test('Idempotency-Key stays the same on the retry after a 401', () async {
      final client = build(api: acceptFreshTokenOnly);
      await client.dio.patch<dynamic>('/me', data: <String, Object?>{});
      expect(client.api.idempotencyKeys, hasLength(2));
      expect(client.api.idempotencyKeys.first, isNotNull);
      expect(client.api.idempotencyKeys.last, client.api.idempotencyKeys.first);
    });

    test('the refresh call carries both headers too', () async {
      final client = build(api: acceptFreshTokenOnly);
      await client.dio.get<dynamic>('/me');
      final RequestOptions refresh = client.refresh.requests.single;
      expect(refresh.headers['Accept-Language'], 'ro');
      expect(refresh.headers['Idempotency-Key'], isNotNull);
    });
  });

  test('a 401 on a public endpoint is passed through untouched', () async {
    final client = build(
      api: (RequestOptions _) async =>
          const ScriptedResponse(401, _unauthorized),
    );
    await expectLater(
      client.dio.post<dynamic>(
        '/auth/otp/verify',
        options: AuthInterceptor.public(),
      ),
      throwsA(isA<DioException>()),
    );
    expect(client.api.requests, hasLength(1));
    expect(client.refresh.requests, isEmpty);
    expect(await tokenStore.read(), _stale);
  });

  test('without a session a 401 is not refreshed', () async {
    await tokenStore.clear();
    final client = build(
      api: (RequestOptions _) async =>
          const ScriptedResponse(401, _unauthorized),
    );
    await expectLater(
      client.dio.get<dynamic>('/me'),
      throwsA(isA<DioException>()),
    );
    expect(client.refresh.requests, isEmpty);
    expect(sessionExpiredCalls, 0);
  });

  test('other errors are not touched', () async {
    final client = build(
      api: (RequestOptions _) async =>
          ScriptedResponse(429, fixtureObject('problem_rate_limited.429.json')),
    );
    final Object? failure = await failureOf(client.dio.get<dynamic>('/me'));
    expect(
      AppErrorMapper.fromObject(failure!),
      const AppError(code: 'RATE_LIMITED', status: 429, retryAfterSeconds: 60),
    );
    expect(client.refresh.requests, isEmpty);
    expect(client.api.requests, hasLength(1));
  });
}
