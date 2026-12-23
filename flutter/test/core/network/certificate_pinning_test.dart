import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:profitnet/core/network/certificate_pinning.dart';

// A self-signed P-256 certificate for `localhost` / 127.0.0.1 (valid until
// 2126) and its key, generated for this test only with:
//
//   openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
//     -nodes -days 36500 -subj /CN=localhost \
//     -addext subjectAltName=DNS:localhost,IP:127.0.0.1
const String _certificatePem = '''
-----BEGIN CERTIFICATE-----
MIIBnDCCAUGgAwIBAgIULo0aRSiAuMuXRc9JhmtIEcnMYg8wCgYIKoZIzj0EAwIw
FDESMBAGA1UEAwwJbG9jYWxob3N0MCAXDTI2MTIxNjE1MTQyNloYDzIxMjYxMTIy
MTUxNDI2WjAUMRIwEAYDVQQDDAlsb2NhbGhvc3QwWTATBgcqhkjOPQIBBggqhkjO
PQMBBwNCAASHDK4pGrikXTEeS1/BV4v+ZF/jqBMY4dJnjbfyM7h1hgY5IiL/pIF5
Je4CshT/mSxWnzbPFdDqrMDgZa//gNC5o28wbTAdBgNVHQ4EFgQUmusfS1hkv7Ee
ZIuF5c1DCHm12MowHwYDVR0jBBgwFoAUmusfS1hkv7EeZIuF5c1DCHm12MowDwYD
VR0TAQH/BAUwAwEB/zAaBgNVHREEEzARgglsb2NhbGhvc3SHBH8AAAEwCgYIKoZI
zj0EAwIDSQAwRgIhAKH/XoMTCxUjKJICUHIMKYXrOSzfCGWZmrU4LChxQKERAiEA
639xX+Y4MVnCklj2iCaxc/PxKYLbL/SVSjw6XJzhI9w=
-----END CERTIFICATE-----
''';

const String _privateKeyPem = '''
-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgblm4T9OHG0AAzIx5
+RYncjsQC0owAIvjmKcTALqzvLehRANCAASHDK4pGrikXTEeS1/BV4v+ZF/jqBMY
4dJnjbfyM7h1hgY5IiL/pIF5Je4CshT/mSxWnzbPFdDqrMDgZa//gNC5
-----END PRIVATE KEY-----
''';

/// The SPKI pin of the certificate above, computed independently with
/// `openssl x509 -pubkey -noout | openssl pkey -pubin -outform der |
/// openssl dgst -sha256 -binary | base64` (the OkHttp format).
const String _pin = 'sha256/ahbNy3xehT/1gBgb5EB/rgoTs89zIvUj5iAUB8TAVeQ=';

/// The SPKI pin of an unrelated key (the "backup" pin).
const String _otherPin = 'sha256/iIIUfB+77GKDnMoXUdNwyJx6Ue+G8jnbuErmJb4lnhE=';

/// SHA-256 of the whole certificate: what the old leaf-hash pinning used.
const String _leafHash = 'IX6WcY4wgZpDZqmluFrxkOvm+yn9CMO+jcPGDmN6j+o=';

Uint8List _der(String pem) => base64.decode(
  pem
      .split('\n')
      .where((String line) => line.isNotEmpty && !line.startsWith('-----'))
      .join(),
);

void main() {
  final Uint8List certificate = _der(_certificatePem);

  group('SPKI pins', () {
    test('the pin is the SHA-256 of the SubjectPublicKeyInfo, not of the '
        'certificate', () {
      expect(base64.encode(sha256.convert(certificate).bytes), _leafHash);
      expect(CertificatePinning.pinOf(certificate), _pin);
    });

    test('the extracted SubjectPublicKeyInfo is the DER SEQUENCE of the '
        'key', () {
      final Uint8List spki = subjectPublicKeyInfoOf(certificate)!;
      // SEQUENCE, 0x59 bytes: id-ecPublicKey + prime256v1 + the point.
      expect(spki.first, 0x30);
      expect(spki.length, 0x59 + 2);
    });

    test('anything that is not a certificate has no pin', () {
      for (final List<int> bytes in <List<int>>[
        <int>[],
        <int>[1, 2, 3, 4],
        <int>[0x30, 0x82, 0xFF, 0xFF, 0x00],
        certificate.sublist(0, 100),
      ]) {
        expect(CertificatePinning.pinOf(Uint8List.fromList(bytes)), isNull);
      }
    });

    test('when enabled, only pinned keys are trusted', () {
      const CertificatePinning pinned = CertificatePinning(
        pins: <String>{_otherPin, _pin},
      );
      expect(pinned.isEnabled, isTrue);
      expect(pinned.isTrusted(certificate), isTrue);
      expect(
        const CertificatePinning(pins: <String>{_otherPin})
            .isTrusted(certificate),
        isFalse,
      );
      expect(
        const CertificatePinning(pins: <String>{'sha256/$_leafHash'})
            .isTrusted(certificate),
        isFalse,
      );
      expect(pinned.isTrusted(Uint8List.fromList(<int>[9, 9])), isFalse);
    });
  });

  test('is disabled until real pins exist', () {
    expect(CertificatePinning.disabled.isEnabled, isFalse);
    expect(CertificatePinning.disabled.isTrusted(certificate), isTrue);

    final Dio dio = Dio();
    final HttpClientAdapter before = dio.httpClientAdapter;
    CertificatePinning.disabled.applyTo(dio);
    expect(dio.httpClientAdapter, same(before));
  });

  group('against a local TLS server', () {
    late HttpServer server;
    late SecurityContext trustTestCertificate;
    late int requestsReceived;

    setUp(() async {
      final SecurityContext serverContext = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(_certificatePem))
        ..usePrivateKeyBytes(utf8.encode(_privateKeyPem));
      server = await HttpServer.bindSecure('127.0.0.1', 0, serverContext);
      requestsReceived = 0;
      server.listen((HttpRequest request) async {
        requestsReceived++;
        request.response.statusCode = 200;
        await request.response.close();
      });
      trustTestCertificate = SecurityContext()
        ..setTrustedCertificatesBytes(utf8.encode(_certificatePem));
    });

    tearDown(() => server.close(force: true));

    Dio client(Set<String> pins) {
      final Dio dio = Dio(
        BaseOptions(baseUrl: 'https://localhost:${server.port}'),
      );
      CertificatePinning(pins: pins)
          .applyTo(dio, securityContext: trustTestCertificate);
      addTearDown(dio.close);
      return dio;
    }

    test(
      'a matching pin (primary or backup) lets the request through',
      () async {
        final Response<dynamic> response = await client(<String>{
          _otherPin,
          _pin,
        }).get<dynamic>('/');
        expect(response.statusCode, 200);
        expect(requestsReceived, 1);
      },
    );

    test(
      'a key matching no pin is refused before the request is sent',
      () async {
        await expectLater(
          client(<String>{_otherPin}).get<dynamic>(
            '/',
            options: Options(
              headers: <String, Object?>{'Authorization': 'Bearer secret'},
            ),
          ),
          throwsA(isA<DioException>()),
        );
        expect(requestsReceived, 0);
      },
    );
  });
}
