import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:profitnet/core/error/app_error.dart';
import 'package:profitnet/core/session/session_state.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_models.dart';
import 'package:profitnet/features/onboarding/presentation/code_screen.dart';
import 'package:profitnet/features/onboarding/presentation/pending_otp_challenge.dart';

import '../../../support/controller_harness.dart';
import '../../../support/test_app.dart';

const OtpChallenge _challenge = OtpChallenge(
  phone: '+40712345678',
  challengeId: 'challenge-1',
  retryAfterSeconds: 30,
);

const VerifiedSession _verified = VerifiedSession(
  tokens: testTokens,
  user: UserProfile(id: 'user-1', displayName: '', onboardingCompleted: false),
);

void main() {
  late Harness harness;

  void whenVerify(Future<VerifiedSession> Function() answer) => when(
    () => harness.repository.verifyOtp(
      challengeId: any(named: 'challengeId'),
      code: any(named: 'code'),
    ),
  ).thenAnswer((_) => answer());

  Future<void> pump(WidgetTester tester) async {
    harness.container
        .read(pendingOtpChallengeProvider.notifier)
        .set(_challenge);
    await pumpScreen(tester, const CodeScreen(), container: harness.container);
  }

  setUp(() => harness = Harness());

  testWidgets('after a network error the same code can be sent again with '
      '"Continue" (retry path, spec 7.4)', (WidgetTester tester) async {
    whenVerify(() async => throw const AppError.network());
    await pump(tester);

    // The 6th digit submits automatically.
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    await tester.pump();
    expect(find.text(ro.errorNetwork), findsOneWidget);
    // The code is kept, so it can simply be sent again.
    expect(find.text('123456'), findsOneWidget);

    whenVerify(() async => _verified);
    await tapText(tester, ro.actionContinue);
    await tester.pump();

    verify(
      () => harness.repository.verifyOtp(
        challengeId: 'challenge-1',
        code: '123456',
      ),
    ).called(2);
    expect(harness.session, isA<SignedIn>());
    await unmountScreen(tester, harness.container);
  });

  testWidgets('while a new code is requested the field and "Resend" are '
      'locked (F-9)', (WidgetTester tester) async {
    final Completer<OtpChallenge> resending = Completer<OtpChallenge>();
    when(() => harness.repository.requestOtp(any()))
        .thenAnswer((_) => resending.future);
    harness.container
        .read(pendingOtpChallengeProvider.notifier)
        .set(
          const OtpChallenge(
            phone: '+40712345678',
            challengeId: 'challenge-1',
            retryAfterSeconds: 0,
          ),
        );
    await pumpScreen(tester, const CodeScreen(), container: harness.container);

    await tapText(tester, ro.codeResend);
    await tester.pump();

    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
    expect(find.text(ro.codeResend), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    resending.complete(_challenge);
    await tester.pump();
    await tester.pump();

    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isFalse);
    expect(find.text(ro.codeResendIn(30)), findsOneWidget);
    await unmountScreen(tester, harness.container);
  });

  testWidgets('"Continue" stays disabled until all 6 digits are typed', (
    WidgetTester tester,
  ) async {
    await pump(tester);

    await tester.enterText(find.byType(TextField), '12345');
    await tester.pump();
    await tapText(tester, ro.actionContinue);

    verifyNever(
      () => harness.repository.verifyOtp(
        challengeId: any(named: 'challengeId'),
        code: any(named: 'code'),
      ),
    );
    await unmountScreen(tester, harness.container);
  });

  testWidgets('a wrong code empties the field', (WidgetTester tester) async {
    whenVerify(
      () async => throw const AppError(code: 'OTP_INVALID', status: 422),
    );
    await pump(tester);

    await tester.enterText(find.byType(TextField), '654321');
    await tester.pump();
    await tester.pump();

    expect(find.text('654321'), findsNothing);
    expect(find.text(ro.errorOtpInvalid), findsOneWidget);
    await unmountScreen(tester, harness.container);
  });
}
