import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:profitnet/core/config/legal_config.dart';
import 'package:profitnet/core/config/release_config.dart';

const String _pinA = 'sha256/ahbNy3xehT/1gBgb5EB/rgoTs89zIvUj5iAUB8TAVeQ=';
const String _pinB = 'sha256/iIIUfB+77GKDnMoXUdNwyJx6Ue+G8jnbuErmJb4lnhE=';

void main() {
  group('parseCertificatePins', () {
    test('splits, trims and ignores blank entries', () {
      expect(parseCertificatePins(''), isEmpty);
      expect(parseCertificatePins(' $_pinA , ,$_pinB,'), <String>{
        _pinA,
        _pinB,
      });
    });

    test('rejects anything that is not sha256/<base64 of 32 bytes>', () {
      for (final String bad in <String>[
        'ahbNy3xehT/1gBgb5EB/rgoTs89zIvUj5iAUB8TAVeQ=',
        'sha1/ahbNy3xehT/1gBgb5EB/rgoTs89zIvUj5iAUB8TAVeQ=',
        'sha256/not base64',
        'sha256/AAAA',
      ]) {
        expect(
          () => parseCertificatePins('$_pinA,$bad'),
          throwsFormatException,
          reason: bad,
        );
      }
    });
  });

  group('releaseConfigProblems (spec 7.9)', () {
    test('a real https host with two pins is fine', () {
      expect(
        releaseConfigProblems(
          apiBaseUrl: 'https://api.profitnet.ro/v1',
          certificatePins: '$_pinA,$_pinB',
          allowUnpinnedRelease: false,
        ),
        isEmpty,
      );
    });

    test('the defaults are not fit for release', () {
      final List<String> problems = releaseConfigProblems(
        apiBaseUrl: BuildDefaults.apiBaseUrl,
        certificatePins: '',
        allowUnpinnedRelease: false,
      );
      expect(problems, hasLength(2));
      expect(problems.join(), contains('.example'));
      expect(problems.join(), contains('0 pin(s)'));
    });

    test('one pin is not enough; duplicates count once', () {
      expect(
        releaseConfigProblems(
          apiBaseUrl: 'https://api.profitnet.ro/v1',
          certificatePins: '$_pinA,$_pinA',
          allowUnpinnedRelease: false,
        ),
        <Matcher>[contains('1 pin(s)')],
      );
    });

    test('https is required, even when unpinned releases are allowed', () {
      for (final String url in <String>[
        'http://api.profitnet.ro/v1',
        'api.profitnet.ro',
        '',
      ]) {
        expect(
          releaseConfigProblems(
            apiBaseUrl: url,
            certificatePins: '$_pinA,$_pinB',
            allowUnpinnedRelease: true,
          ),
          isNotEmpty,
          reason: url,
        );
      }
    });

    test('allowUnpinnedRelease skips the host and pin checks only', () {
      expect(
        releaseConfigProblems(
          apiBaseUrl: BuildDefaults.apiBaseUrl,
          certificatePins: '',
          allowUnpinnedRelease: true,
        ),
        isEmpty,
      );
      expect(
        releaseConfigProblems(
          apiBaseUrl: 'https://profitnet.example',
          certificatePins: 'garbage',
          allowUnpinnedRelease: true,
        ),
        <Matcher>[contains('malformed')],
      );
    });

    test('ensureReleaseConfig throws a readable StateError', () {
      expect(
        () => ensureReleaseConfig(
          apiBaseUrl: BuildDefaults.apiBaseUrl,
          certificatePins: '',
          allowUnpinnedRelease: false,
        ),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            allOf(contains('refuses to start'), contains('ALLOW_UNPINNED')),
          ),
        ),
      );
      ensureReleaseConfig(
        apiBaseUrl: 'https://api.profitnet.ro/v1',
        certificatePins: '$_pinA,$_pinB',
        allowUnpinnedRelease: false,
      );
    });
  });

  test('legal documents and policy version default to the spec values', () {
    const LegalConfig legal = LegalConfig.fromEnvironment();
    expect(legal.termsUrl, 'https://profitnet.example/legal/terms');
    expect(legal.privacyUrl, 'https://profitnet.example/legal/privacy');
    expect(legal.policyVersion, '2026-11');
  });

  group('tool/check_release_config.dart', () {
    final String? flutterRoot = Platform.environment['FLUTTER_ROOT'];
    final String dart = flutterRoot == null ? 'dart' : '$flutterRoot/bin/dart';

    Future<ProcessResult> run(List<String> arguments) => Process.run(
      dart,
      <String>['run', 'tool/check_release_config.dart', ...arguments],
      environment: <String, String>{
        'API_BASE_URL': '',
        'CERTIFICATE_PINS': '',
        'ALLOW_UNPINNED_RELEASE': '',
      },
    );

    const Timeout compileTime = Timeout(Duration(minutes: 3));

    test('fails without any input', timeout: compileTime, () async {
      final ProcessResult result = await run(const <String>[]);
      expect(result.exitCode, 1);
      expect(result.stderr, contains('NOT fit for release'));
    });

    test(
      'passes with a real host and two pins',
      timeout: compileTime,
      () async {
        final ProcessResult result = await run(const <String>[
          '--api-base-url=https://api.profitnet.ro/v1',
          '--certificate-pins=$_pinA,$_pinB',
        ]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
      },
    );
  });
}
