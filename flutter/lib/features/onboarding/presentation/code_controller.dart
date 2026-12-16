import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/error/app_error.dart';
import 'package:profitnet/core/error/failure_handling.dart';
import 'package:profitnet/core/session/session_controller.dart';
import 'package:profitnet/features/onboarding/di/onboarding_providers.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_models.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_repository.dart';
import 'package:profitnet/features/onboarding/presentation/deadline_countdown.dart';
import 'package:profitnet/features/onboarding/presentation/pending_otp_challenge.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'code_controller.freezed.dart';
part 'code_controller.g.dart';

@freezed
abstract class CodeState with _$CodeState {
  const factory CodeState({
    /// E.164 number the code was sent to; empty if there is no challenge.
    @Default('') String phone,

    /// Remaining wait before the code can be re-sent; 0 enables "Resend".
    @Default(0) int secondsUntilResend,
    @Default(false) bool isSubmitting,
    @Default(false) bool isResending,
    AppError? error,

    /// Incremented every time the input field must be emptied
    /// (after `OTP_INVALID`).
    @Default(0) int clearInputSignal,
  }) = _CodeState;

  const CodeState._();

  bool get canResend =>
      secondsUntilResend == 0 && !isSubmitting && !isResending;

  /// Whether a request is running; the code field is locked meanwhile.
  bool get isBusy => isSubmitting || isResending;
}

/// Step 3: verifies the 6-digit code and owns the resend countdown.
@riverpod
class CodeController extends _$CodeController {
  static final RegExp _sixDigits = RegExp(r'^[0-9]{6}$');

  late final DeadlineCountdown _resendCountdown = DeadlineCountdown((
    int secondsLeft,
  ) {
    if (ref.mounted) {
      state = state.copyWith(secondsUntilResend: secondsLeft);
    }
  });

  @override
  CodeState build() {
    ref.onDispose(_resendCountdown.cancel);
    final OtpChallenge? challenge = ref.read(pendingOtpChallengeProvider);
    if (challenge == null) {
      return const CodeState();
    }
    return CodeState(
      phone: challenge.phone,
      secondsUntilResend: _resendCountdown.start(challenge.retryAfterSeconds),
    );
  }

  /// Whether [code] is complete and may be submitted now.
  bool canSubmit(String code) => !state.isBusy && _sixDigits.hasMatch(code);

  /// Verifies [code]. Ignored unless it is exactly 6 digits and no request
  /// is running. Called automatically at the 6th digit and again by the
  /// "Continue" button or the keyboard action, e.g. after a network error.
  Future<void> submit(String code) async {
    final OtpChallenge? challenge = ref.read(pendingOtpChallengeProvider);
    if (challenge == null || !canSubmit(code)) {
      return;
    }
    final OnboardingRepository repository = ref.read(
      onboardingRepositoryProvider,
    );
    final SessionController session = ref.read(
      sessionControllerProvider.notifier,
    );
    final PendingOtpChallenge pending = ref.read(
      pendingOtpChallengeProvider.notifier,
    );
    final AppLogger logger = ref.read(appLoggerProvider);
    state = state.copyWith(isSubmitting: true, error: null);
    try {
      final VerifiedSession verified = await repository.verifyOtp(
        challengeId: challenge.challengeId,
        code: code,
      );
      // Persists the tokens securely and forgets the saved phone number;
      // the router reacts to the new session (Home if onboarding was
      // completed before, Consents otherwise).
      await session.signIn(
        tokens: verified.tokens,
        displayName: verified.user.displayName,
        onboardingCompleted: verified.user.onboardingCompleted,
      );
      pending.clear();
    } on Object catch (error, stackTrace) {
      _fail(
        appErrorFrom(
          error,
          stackTrace,
          logger: logger,
          operation: 'code_submit',
        ),
      );
    }
  }

  /// Requests a new code once the countdown has expired.
  Future<void> resend() async {
    final OtpChallenge? challenge = ref.read(pendingOtpChallengeProvider);
    if (!state.canResend || challenge == null) {
      return;
    }
    final OnboardingRepository repository = ref.read(
      onboardingRepositoryProvider,
    );
    final PendingOtpChallenge pending = ref.read(
      pendingOtpChallengeProvider.notifier,
    );
    final AppLogger logger = ref.read(appLoggerProvider);
    state = state.copyWith(isResending: true, error: null);
    try {
      final OtpChallenge renewed = await repository.requestOtp(challenge.phone);
      pending.set(renewed);
      if (!ref.mounted) {
        return;
      }
      state = state.copyWith(
        isResending: false,
        secondsUntilResend: _resendCountdown.start(renewed.retryAfterSeconds),
      );
    } on Object catch (error, stackTrace) {
      _fail(
        appErrorFrom(
          error,
          stackTrace,
          logger: logger,
          operation: 'code_resend',
        ),
      );
    }
  }

  void _fail(AppError error) {
    if (!ref.mounted) {
      return;
    }
    state = state.copyWith(
      isSubmitting: false,
      isResending: false,
      error: error,
      clearInputSignal: error.code == AppErrorCode.otpInvalid
          ? state.clearInputSignal + 1
          : state.clearInputSignal,
      // Rate limiting blocks "Resend" for the wait the server asked for
      // (the shared 60 s default when it named none), spec 7.3.
      secondsUntilResend: error.isRateLimited
          ? _resendCountdown.start(error.retryAfterOrDefault)
          : state.secondsUntilResend,
    );
  }
}
