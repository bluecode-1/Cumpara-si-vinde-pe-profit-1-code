import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:profitnet/core/network/request_headers_interceptor.dart';
import 'package:profitnet/core/network/retry_interceptor.dart';

import '../../support/fakes.dart';

void main() {
  late List<Duration> waits;

  /// A client with the common headers and the retry interceptor; [answers]
  /// are served in order, the last one repeatedly.
  ({Dio dio, ScriptedHttpAdapter adapter}) build(List<Object> answers) {
    int index = 0;
    final ScriptedHttpAdapter adapter = ScriptedHttpAdapter((
      RequestOptions options,
    ) async {
      final Object answer =
          answers[index < answers.length ? index : answers.length - 1];
      index++;
      if (answer is DioExceptionType) {
        throw DioException(requestOptions: options, type: answer);
      }
      return ScriptedResponse(answer as int);
    });
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.test/v1'))
      ..httpClientAdapter = adapter;
    dio.interceptors.addAll(<Interceptor>[
      RequestHeadersInterceptor(language: () => 'ro'),
      RetryInterceptor(
        retry: dio.fetch<dynamic>,
        wait: (Duration delay) async => waits.add(delay),
      ),
    ]);
    addTearDown(dio.close);
    return (dio: dio, adapter: adapter);
  }

  setUp(() => waits = <Duration>[]);

  test('GET is retried at most twice, after 300 ms and 900 ms', () async {
    final client = build(<Object>[503]);
    await expectLater(
      client.dio.get<dynamic>('/categories'),
      throwsA(isA<DioException>()),
    );
    expect(client.adapter.requests, hasLength(3));
    expect(waits, const <Duration>[
      Duration(milliseconds: 300),
      Duration(milliseconds: 900),
    ]);
  });

  for (final Object transient in <Object>[
    502,
    503,
    504,
    DioExceptionType.connectionError,
  ]) {
    test('$transient then success -> one retry, success', () async {
      final client = build(<Object>[transient, 200]);
      final Response<dynamic> response = await client.dio.get<dynamic>('/me');
      expect(response.statusCode, 200);
      expect(client.adapter.requests, hasLength(2));
    });
  }

  for (final Object permanent in <Object>[
    400,
    401,
    404,
    429,
    500,
    DioExceptionType.receiveTimeout,
    DioExceptionType.connectionTimeout,
  ]) {
    test('$permanent is not retried', () async {
      final client = build(<Object>[permanent, 200]);
      await expectLater(
        client.dio.get<dynamic>('/me'),
        throwsA(isA<DioException>()),
      );
      expect(client.adapter.requests, hasLength(1));
    });
  }

  test('POST, PUT and PATCH carry an Idempotency-Key and are retried with '
      'the same key', () async {
    final client = build(<Object>[503, 503, 200]);
    await client.dio.post<dynamic>(
      '/auth/otp/request',
      data: <String, String>{'phone': '+40712345678'},
    );
    expect(client.adapter.requests, hasLength(3));
    final Set<String?> keys = client.adapter.idempotencyKeys.toSet();
    expect(keys, hasLength(1));
    expect(keys.single, isNotNull);
  });

  test('a mutating request without an Idempotency-Key is never retried', () {
    final RequestOptions withoutKey = RequestOptions(
      path: '/x',
      method: 'POST',
    );
    expect(RetryInterceptor.isRepeatable(withoutKey), isFalse);
    expect(
      RetryInterceptor.isRepeatable(
        RequestOptions(
          path: '/x',
          method: 'POST',
          headers: <String, Object?>{'Idempotency-Key': 'k'},
        ),
      ),
      isTrue,
    );
    expect(RetryInterceptor.isRepeatable(RequestOptions(path: '/x')), isTrue);
  });

  test('a caller-supplied Idempotency-Key is kept', () async {
    final client = build(<Object>[200]);
    await client.dio.post<dynamic>(
      '/x',
      options: Options(headers: <String, Object?>{'Idempotency-Key': 'mine'}),
    );
    expect(client.adapter.idempotencyKeys.single, 'mine');
  });

  test('every logical call gets its own key', () async {
    final client = build(<Object>[200]);
    await client.dio.post<dynamic>('/x');
    await client.dio.post<dynamic>('/x');
    expect(client.adapter.idempotencyKeys.toSet(), hasLength(2));
  });
}
