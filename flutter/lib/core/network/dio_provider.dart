import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:profitnet/core/error/app_error.dart';
import 'package:profitnet/core/localization/app_language.dart';
import 'package:profitnet/core/network/api_config.dart';
import 'package:profitnet/core/network/auth_interceptor.dart';
import 'package:profitnet/core/network/fake_api_interceptor.dart';
import 'package:profitnet/core/network/request_headers_interceptor.dart';
import 'package:profitnet/core/network/retry_interceptor.dart';
import 'package:profitnet/core/network/token_pair_dto.dart';
import 'package:profitnet/core/security/auth_tokens.dart';
import 'package:profitnet/core/security/session_tokens.dart';
import 'package:profitnet/core/session/session_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'dio_provider.g.dart';

/// The in-memory backend used in demo mode; `null` in every other case.
///
/// `kReleaseMode` is a compile-time constant, so in release builds this is
/// constant-folded to `null` and the fake is removed by tree shaking.
@Riverpod(keepAlive: true)
FakeApiInterceptor? fakeApi(Ref ref) {
  if (kReleaseMode) {
    return null;
  }
  return ref.watch(apiConfigProvider).useFakeApi ? FakeApiInterceptor() : null;
}

/// The HTTP client used by every feature.
@Riverpod(keepAlive: true)
Dio dio(Ref ref) {
  final Dio dio = createApiClient(
    config: ref.watch(apiConfigProvider),
    session: ref.watch(sessionTokensProvider),
    fakeApi: ref.watch(fakeApiProvider),
    language: ref.watch(appLanguageProvider),
    onSessionExpired: () =>
        ref.read(sessionControllerProvider.notifier).signOut(),
  );
  ref.onDispose(dio.close);
  return dio;
}

/// `POST /auth/refresh` statuses that mean "this refresh token is no good";
/// everything else is a transient failure (spec 7.1).
const Set<int> refreshRejectedStatuses = <int>{400, 401, 403};

/// Builds the API client: common headers, [AuthInterceptor], automatic
/// retries, certificate pinning and, in demo mode only, the fake backend.
Dio createApiClient({
  required ApiConfig config,
  required SessionTokens session,
  required Future<void> Function() onSessionExpired,
  LanguageResolver? language,
  FakeApiInterceptor? fakeApi,
  @visibleForTesting HttpClientAdapter? refreshAdapter,
  @visibleForTesting
  List<Duration> retryDelays = RetryInterceptor.defaultDelays,
}) {
  final BaseOptions options = BaseOptions(
    baseUrl: config.baseUrl,
    connectTimeout: const Duration(seconds: 15),
    sendTimeout: const Duration(seconds: 30),
    receiveTimeout: const Duration(seconds: 30),
    contentType: Headers.jsonContentType,
    headers: <String, Object?>{'Accept': 'application/json'},
  );
  final LanguageResolver resolveLanguage =
      language ?? () => AppLanguage.fallback.languageCode;

  // Refreshing uses its own client without the auth interceptor: a 401 from
  // /auth/refresh must never trigger another refresh.
  final Dio refreshClient = Dio(options);
  if (refreshAdapter != null) {
    refreshClient.httpClientAdapter = refreshAdapter;
  }
  final Dio client = Dio(options);
  config.pinning.applyTo(client);
  if (refreshAdapter == null) {
    config.pinning.applyTo(refreshClient);
  }

  refreshClient.interceptors.addAll(<Interceptor>[
    RequestHeadersInterceptor(language: resolveLanguage),
    RetryInterceptor(retry: refreshClient.fetch<dynamic>, delays: retryDelays),
  ]);
  // Order matters. Requests pass top to bottom, errors too: the auth
  // interceptor sees a 401 first, the retry interceptor sees what is left.
  client.interceptors.addAll(<Interceptor>[
    RequestHeadersInterceptor(language: resolveLanguage),
    AuthInterceptor(
      session: session,
      refresh: (String refreshToken) =>
          _refreshTokens(refreshClient, refreshToken),
      retry: client.fetch<dynamic>,
      onSessionExpired: onSessionExpired,
    ),
    RetryInterceptor(retry: client.fetch<dynamic>, delays: retryDelays),
  ]);

  if (!kReleaseMode && fakeApi != null) {
    // Last in the chain, so that requests reach it with the token attached.
    client.interceptors.add(fakeApi);
    refreshClient.interceptors.add(fakeApi);
  }
  return client;
}

/// Calls `POST /auth/refresh` and classifies the outcome for
/// [SessionTokens.refresh]: [RefreshRejected] for 400/401/403, the original
/// error for every other failure, and an [AppError] for a success response
/// that carries no usable tokens.
Future<AuthTokens> _refreshTokens(
  Dio refreshClient,
  String refreshToken,
) async {
  final Response<dynamic> response;
  try {
    response = await refreshClient.post<dynamic>(
      '/auth/refresh',
      data: <String, String>{'refreshToken': refreshToken},
    );
  } on DioException catch (error) {
    final int? status = error.response?.statusCode;
    if (status != null && refreshRejectedStatuses.contains(status)) {
      throw RefreshRejected(status);
    }
    rethrow;
  }
  final DateTime receivedAt = clock.now();
  try {
    final TokenPairDto dto = TokenPairDto.fromJson(
      response.data as Map<String, dynamic>,
    );
    if (dto.accessToken.isNotEmpty && dto.refreshToken.isNotEmpty) {
      return dto.toTokens(receivedAt: receivedAt);
    }
  } on Object {
    // Falls through: not a token pair.
  }
  throw AppError.unknown(status: response.statusCode);
}
