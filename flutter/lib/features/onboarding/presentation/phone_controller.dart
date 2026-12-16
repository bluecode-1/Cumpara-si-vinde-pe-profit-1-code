import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:profitnet/core/diagnostics/app_logger.dart';
import 'package:profitnet/core/error/app_error.dart';
import 'package:profitnet/core/error/failure_handling.dart';
import 'package:profitnet/core/session/session_controller.dart';
import 'package:profitnet/features/onboarding/di/onboarding_providers.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_models.dart';
import 'package:profitnet/features/onboarding/domain/onboarding_repository.dart';
import 'package:profitnet/features/onboarding/domain/phone_number_normalizer.dart';
import 'package:profitnet/features/onboarding/presentation/deadline_countdown.dart';
import 'package:profitnet/features/onboarding/presentation/pending_otp_challenge.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'phone_controller.freezed.dart';
part 'phone_controller.g.dart';

@freezed
abstract class PhoneState with _$PhoneState {
  const factory PhoneState({
    @Default(false) bool isSubmitting,

    /// The input failed local validation; no request was made.
    @Default(false) bool isInvalidNumber,

    /// The request failed.
    AppError? error,

    /// After a rate-limited answer: seconds until a code may be requested
    /// again. "Send code" stays disabled meanwhile (spec 7.3).
    @Default(0) int secondsUntilRetry,

    /// Set once the code has been sent: the screen moves on to Code.
    OtpChallenge? sentChallenge,
  }) = _PhoneState;

  const PhoneState._();

  bool get canSubmit => !isSubmitting && secondsUntilRetry == 0;
}

/// Step 2: validates the number and requests the SMS code.
@riverpod
class PhoneController extends _$PhoneController {
  late final DeadlineCountdown _retryCountdown = DeadlineCountdown(_onTick);

  @override
  PhoneState build() {
    ref.onDispose(_retryCountdown.cancel);
    return const PhoneState();
  }

  /// Clears a previous error as soon as the user edits the number; a
  /// rate-limit wait stays in force (with its message).
  void inputChanged() {
    if (state.secondsUntilRetry > 0) {
      if (state.isInvalidNumber) {
        state = state.copyWith(isInvalidNumber: false);
      }
      return;
    }
    if (state.isInvalidNumber || state.error != null) {
      state = const PhoneState();
    }
  }

  Future<void> submit(String rawInput) async {
    if (!state.canSubmit) {
      return;
    }
    final String? phone = PhoneNumberNormalizer.normalize(rawInput);
    if (phone == null) {
      state = const PhoneState(isInvalidNumber: true);
      return;
    }
    final OnboardingRepository repository = ref.read(
      onboardingRepositoryProvider,
    );
    final PendingOtpChallenge pending = ref.read(
      pendingOtpChallengeProvider.notifier,
    );
    final SessionController session = ref.read(
      sessionControllerProvider.notifier,
    );
    final AppLogger logger = ref.read(appLoggerProvider);
    state = const PhoneState(isSubmitting: true);
    try {
      final OtpChallenge challenge = await repository.requestOtp(phone);
      pending.set(challenge);
      // Lets the app reopen here, number filled in, if it is closed before
      // the code is entered (spec 7.5). Never throws.
      await session.rememberPhone(phone);
      if (ref.mounted) {
        state = PhoneState(sentChallenge: challenge);
      }
    } on Object catch (error, stackTrace) {
      final AppError appError = appErrorFrom(
        error,
        stackTrace,
        logger: logger,
        operation: 'phone_submit',
      );
      if (ref.mounted) {
        state = PhoneState(
          error: appError,
          secondsUntilRetry: appError.isRateLimited
              ? _retryCountdown.start(appError.retryAfterOrDefault)
              : 0,
        );
      }
    }
  }

  void _onTick(int secondsLeft) {
    if (!ref.mounted) {
      return;
    }
    state = secondsLeft == 0
        // The wait is over: so is the rate-limit message.
        ? state.copyWith(
            secondsUntilRetry: 0,
            error: (state.error?.isRateLimited ?? false) ? null : state.error,
          )
        : state.copyWith(secondsUntilRetry: secondsLeft);
  }
}
