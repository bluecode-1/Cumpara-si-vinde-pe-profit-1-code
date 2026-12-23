import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/error/app_error.dart';
import 'package:profitnet/core/error/app_error_mapper.dart';
import 'package:profitnet/core/error/error_messages.dart';
import 'package:profitnet/core/error/failure_handling.dart';
import 'package:profitnet/core/network/api_call.dart';

import '../../support/fixtures.dart';
import '../../support/test_app.dart';

void main() {
  final RequestOptions request = RequestOptions(path: '/auth/otp/verify');

  DioException badResponse(
    int status,
    Object? body, {
    Map<String, List<String>> headers = const <String, List<String>>{},
  }) => DioException.badResponse(
    statusCode: status,
    requestOptions: request,
    response: Response<dynamic>(
      requestOptions: request,
      statusCode: status,
      data: body,
      headers: Headers.fromMap(headers),
    ),
  );

  group('problem+json', () {
    test('OTP_INVALID fixture maps to code and status', () {
      final AppError error = AppErrorMapper.fromDioException(
        badResponse(422, fixtureObject('problem_otp_invalid.422.json')),
      );
      expect(error, const AppError(code: 'OTP_INVALID', status: 422));
      expect(error.retryAfterSeconds, isNull);
    });

    test('RATE_LIMITED fixture maps to code, status and the body delay', () {
      final AppError error = AppErrorMapper.fromDioException(
        badResponse(429, fixtureObject('problem_rate_limited.429.json')),
      );
      expect(error.code, 'RATE_LIMITED');
      expect(error.status, 429);
      expect(error.retryAfterSeconds, 60);
      expect(error.isRateLimited, isTrue);
    });

    test('a body left as raw JSON text is still decoded', () {
      final AppError error = AppErrorMapper.fromResponse(
        status: 422,
        body: readFixture('problem_otp_invalid.422.json'),
      );
      expect(error, const AppError(code: 'OTP_INVALID', status: 422));
    });

    test('falls back to the status inside the document', () {
      final AppError error = AppErrorMapper.fromResponse(
        status: null,
        body: fixtureObject('problem_rate_limited.429.json'),
      );
      expect(error.status, 429);
    });

    test('the server detail is never carried into AppError', () {
      final AppError error = AppErrorMapper.fromResponse(
        status: 422,
        body: fixtureObject('problem_otp_invalid.422.json'),
      );
      expect(error.toString(), isNot(contains('expirat')));
    });

    test('field errors are kept; only their names are printed', () {
      final AppError error = AppErrorMapper.fromResponse(
        status: 422,
        body: <String, dynamic>{
          'type': 'about:blank',
          'title': 'Invalid',
          'status': 422,
          'code': 'VALIDATION_FAILED',
          'errors': <String, dynamic>{
            'displayName': <String>['too long: Ionescu-Popescu'],
          },
        },
      );
      expect(error.code, AppErrorCode.validationFailed);
      expect(error.hasFieldError('displayName'), isTrue);
      expect(error.fieldErrors['displayName'], hasLength(1));
      expect(error.toString(), contains('displayName'));
      expect(error.toString(), isNot(contains('Ionescu')));
    });
  });

  group('Retry-After (spec 7.3)', () {
    final Map<String, dynamic> problemWithoutDelay = <String, dynamic>{
      'type': 'about:blank',
      'title': 'Too many',
      'status': 429,
      'code': 'RATE_LIMITED',
    };

    test('the header wins over the body', () {
      final AppError error = AppErrorMapper.fromDioException(
        badResponse(
          429,
          fixtureObject('problem_rate_limited.429.json'),
          headers: <String, List<String>>{
            'Retry-After': <String>['17'],
          },
        ),
      );
      expect(error.retryAfterSeconds, 17);
    });

    test('the body is used without a header', () {
      expect(
        AppErrorMapper.fromResponse(
          status: 429,
          body: <String, dynamic>{
            ...problemWithoutDelay,
            'retryAfterSeconds': 42,
          },
        ).retryAfterSeconds,
        42,
      );
    });

    test('without header or body value a 429 waits the shared 60 s', () {
      final AppError error = AppErrorMapper.fromResponse(
        status: 429,
        body: problemWithoutDelay,
      );
      expect(error.retryAfterSeconds, 60);
      expect(AppError.defaultRetryAfterSeconds, 60);
    });

    test('a 429 without any problem body still waits 60 s', () {
      final AppError error = AppErrorMapper.fromResponse(
        status: 429,
        body: '<html>slow down</html>',
      );
      expect(error.isRateLimited, isTrue);
      expect(error.retryAfterSeconds, 60);
    });

    test('a malformed or negative value falls through to the next source', () {
      expect(
        AppErrorMapper.fromResponse(
          status: 429,
          body: <String, dynamic>{
            ...problemWithoutDelay,
            'retryAfterSeconds': -5,
          },
          retryAfterHeader: 'Wed, 21 Oct 2026 07:28:00 GMT',
        ).retryAfterSeconds,
        60,
      );
    });

    test('header parsing', () {
      expect(AppErrorMapper.parseRetryAfterSeconds('120'), 120);
      expect(AppErrorMapper.parseRetryAfterSeconds(' 5 '), 5);
      expect(AppErrorMapper.parseRetryAfterSeconds('0'), 0);
      expect(AppErrorMapper.parseRetryAfterSeconds(null), isNull);
      expect(AppErrorMapper.parseRetryAfterSeconds(''), isNull);
      expect(AppErrorMapper.parseRetryAfterSeconds('-1'), isNull);
      expect(AppErrorMapper.parseRetryAfterSeconds('1.5'), isNull);
      expect(
        AppErrorMapper.parseRetryAfterSeconds('Wed, 21 Oct 2026 07:28:00 GMT'),
        isNull,
      );
    });

    test('non-rate-limited errors carry no delay', () {
      expect(
        AppErrorMapper.fromResponse(status: 503, body: null).retryAfterSeconds,
        isNull,
      );
      expect(const AppError.network().retryAfterOrDefault, 60);
    });
  });

  group('non-problem responses', () {
    for (final Object? body in <Object?>[
      null,
      '<html>Bad gateway</html>',
      <String, dynamic>{'message': 'no code member'},
      <dynamic>[1, 2, 3],
      '',
    ]) {
      test('body $body -> UNKNOWN with the HTTP status', () {
        expect(
          AppErrorMapper.fromDioException(badResponse(502, body)),
          const AppError.unknown(status: 502),
        );
      });
    }
  });

  group('transport failures', () {
    test('connectionError -> NETWORK', () {
      final AppError error = AppErrorMapper.fromDioException(
        DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
        ),
      );
      expect(error, const AppError.network());
      expect(error.isNetwork, isTrue);
      expect(error.status, isNull);
    });

    for (final DioExceptionType type in <DioExceptionType>[
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
    ]) {
      test('${type.name} -> TIMEOUT', () {
        final AppError error = AppErrorMapper.fromDioException(
          DioException(requestOptions: request, type: type),
        );
        expect(error, const AppError.timeout());
        expect(error.status, isNull);
      });
    }

    test('cancel / unknown -> UNKNOWN', () {
      expect(
        AppErrorMapper.fromDioException(
          DioException(requestOptions: request, type: DioExceptionType.cancel),
        ),
        const AppError.unknown(),
      );
      expect(
        AppErrorMapper.fromObject(StateError('x')),
        const AppError.unknown(),
      );
    });

    test('an AppError produced by an interceptor passes through', () {
      expect(
        AppErrorMapper.fromDioException(
          badResponse(
            401,
            null,
          ).copyWith(error: const AppError.sessionExpired()),
        ),
        const AppError.sessionExpired(),
      );
    });
  });

  group('apiCall', () {
    test('rethrows Dio failures as AppError', () {
      expect(
        apiCall<void>(
          () async => throw DioException(
            requestOptions: request,
            type: DioExceptionType.connectionError,
          ),
          operation: 'POST /auth/otp/verify',
          logger: RecordingLogger(),
        ),
        throwsA(const AppError.network()),
      );
    });

    test('a response that does not match the contract becomes UNKNOWN and '
        'is logged with the endpoint and error type only', () async {
      final RecordingLogger logger = RecordingLogger();
      await expectLater(
        apiCall<void>(
          () async => throw const FormatException('bad json: +40712345678'),
          operation: 'GET /me',
          logger: logger,
        ),
        throwsA(const AppError.unknown()),
      );
      await expectLater(
        apiCall<String>(
          () async => (null as dynamic) as String,
          operation: 'PATCH /me',
          logger: logger,
        ),
        throwsA(const AppError.unknown()),
      );
      expect(logger.lines, <Object>[
        'error response_decode_failed operation=GET /me error=FormatException',
        startsWith('error response_decode_failed operation=PATCH /me error='),
      ]);
      expect(logger.lines.join(), isNot(contains('+40')));
    });
  });

  group('appErrorFrom (F-2)', () {
    test('an AppError passes through unlogged', () {
      final RecordingLogger logger = RecordingLogger();
      expect(
        appErrorFrom(
          const AppError.network(),
          StackTrace.current,
          logger: logger,
          operation: 'x',
        ),
        const AppError.network(),
      );
      expect(logger.lines, isEmpty);
    });

    test('anything else becomes UNKNOWN and is logged by type', () {
      final RecordingLogger logger = RecordingLogger();
      expect(
        appErrorFrom(
          StateError('secret 123456'),
          StackTrace.current,
          logger: logger,
          operation: 'code_submit',
        ),
        const AppError.unknown(),
      );
      expect(logger.lines, <String>[
        'error unexpected_failure operation=code_submit error=StateError',
      ]);
    });
  });

  group('user-facing messages come from resources (spec 7.8)', () {
    final Map<AppError, String> table = <AppError, String>{
      const AppError(code: 'OTP_INVALID', status: 422): ro.errorOtpInvalid,
      const AppError(code: 'RATE_LIMITED', status: 429): ro.errorRateLimited,
      const AppError(code: 'SOMETHING', status: 429): ro.errorRateLimited,
      const AppError(code: 'VALIDATION_FAILED', status: 422):
          ro.errorValidation,
      const AppError(code: 'SOMETHING', status: 400): ro.errorValidation,
      const AppError(code: 'SOMETHING', status: 422): ro.errorValidation,
      const AppError(code: 'UNAUTHORIZED', status: 401): ro.errorSessionExpired,
      const AppError(code: 'REFRESH_TOKEN_INVALID', status: 401):
          ro.errorSessionExpired,
      const AppError(code: 'SOMETHING', status: 401): ro.errorSessionExpired,
      const AppError.sessionExpired(): ro.errorSessionExpired,
      const AppError.unknown(status: 500): ro.errorServer,
      const AppError.unknown(status: 503): ro.errorServer,
      const AppError.timeout(): ro.errorTimeout,
      const AppError.network(): ro.errorNetwork,
      const AppError.unknown(): ro.errorGeneric,
      const AppError(code: 'SOMETHING_NEW', status: 404): ro.errorGeneric,
      const AppError(code: 'SOMETHING_NEW', status: 403): ro.errorGeneric,
    };
    for (final MapEntry<AppError, String> entry in table.entries) {
      test('${entry.key} -> "${entry.value}"', () {
        expect(messageForError(ro, entry.key), entry.value);
      });
    }

    test('the Romanian texts are those of the spec', () {
      expect(
        ro.errorServer,
        'Serverul nu răspunde momentan. Încearcă din nou puțin mai târziu.',
      );
      expect(
        ro.errorTimeout,
        'Conexiunea a durat prea mult. Încearcă din nou.',
      );
      expect(
        ro.errorSessionExpired,
        'Sesiunea a expirat. Intră din nou în cont.',
      );
      expect(
        ro.errorValidation,
        'Verifică datele introduse și încearcă din nou.',
      );
    });
  });
}
