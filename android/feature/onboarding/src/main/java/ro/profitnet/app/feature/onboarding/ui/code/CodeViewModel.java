package ro.profitnet.app.feature.onboarding.ui.code;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.lifecycle.LiveData;
import androidx.lifecycle.MutableLiveData;
import androidx.lifecycle.SavedStateHandle;
import androidx.lifecycle.ViewModel;

import java.util.Objects;

import javax.inject.Inject;

import dagger.hilt.android.lifecycle.HiltViewModel;
import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.Clock;
import ro.profitnet.app.core.common.Event;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.designsystem.ErrorMessages;
import ro.profitnet.app.core.model.AuthSession;
import ro.profitnet.app.feature.onboarding.domain.RequestOtpUseCase;
import ro.profitnet.app.feature.onboarding.domain.VerifyOtpUseCase;
import ro.profitnet.app.feature.onboarding.domain.model.OtpRequest;

/**
 * The code screen (docs/06-flux-onboarding.md, 3 and 7.4).
 *
 * <ul>
 *   <li>The code is submitted automatically when the field changes to six digits, and again
 *       with {@link #onContinue()} (the Continue button or the keyboard's Done action), which is
 *       how the user retries after a network or rate-limit error.</li>
 *   <li>The same text reported again (e.g. when the view restores its state after a rotation)
 *       is not a change and is never submitted.</li>
 *   <li>The resend countdown runs to a deadline on the wall clock that survives process death.
 *       A rate-limit error restarts it with the error's waiting time.</li>
 * </ul>
 */
@HiltViewModel
public class CodeViewModel extends ViewModel {

    /** Navigation argument names; must match the arguments of the code destination. */
    static final String ARG_PHONE = "phone";
    static final String ARG_CHALLENGE_ID = "challengeId";
    static final String ARG_RETRY_AFTER_SECONDS = "retryAfterSeconds";
    /** Saved state: when resending becomes possible (epoch milliseconds). */
    static final String KEY_RESEND_DEADLINE = "resendDeadlineMillis";

    private static final long SECOND_MILLIS = 1000L;

    private final VerifyOtpUseCase verifyOtp;
    private final RequestOtpUseCase requestOtp;
    private final Countdown countdown;
    private final AppExecutors executors;
    private final Clock clock;
    private final SavedStateHandle savedStateHandle;

    private final String phone;
    private String challengeId;
    private long resendDeadlineMillis;
    /** The text last reported by the field; {@code null} until the first report. */
    @Nullable
    private String lastCode;

    private final MutableLiveData<CodeUiState> state;
    private final MutableLiveData<Event<CodeDestination>> navigation = new MutableLiveData<>();
    private final MutableLiveData<Event<Boolean>> clearCode = new MutableLiveData<>();

    @Inject
    public CodeViewModel(VerifyOtpUseCase verifyOtp, RequestOtpUseCase requestOtp,
            Countdown countdown, AppExecutors executors, Clock clock,
            SavedStateHandle savedStateHandle) {
        this.verifyOtp = verifyOtp;
        this.requestOtp = requestOtp;
        this.countdown = countdown;
        this.executors = executors;
        this.clock = clock;
        this.savedStateHandle = savedStateHandle;

        this.phone = requireArg(savedStateHandle, ARG_PHONE);
        this.challengeId = requireArg(savedStateHandle, ARG_CHALLENGE_ID);
        Long savedDeadline = savedStateHandle.get(KEY_RESEND_DEADLINE);
        if (savedDeadline != null) {
            resendDeadlineMillis = savedDeadline;
        } else {
            Integer retry = savedStateHandle.get(ARG_RETRY_AFTER_SECONDS);
            resendDeadlineMillis = deadlineIn(retry == null ? 0 : retry);
            savedStateHandle.set(KEY_RESEND_DEADLINE, resendDeadlineMillis);
        }

        this.state = new MutableLiveData<>(new CodeUiState(phone, false, false, null,
                Countdown.secondsUntil(resendDeadlineMillis, clock.nowMillis())));
        startCountdown();
    }

    public LiveData<CodeUiState> getState() {
        return state;
    }

    /** Fired once after a successful verification. */
    public LiveData<Event<CodeDestination>> getNavigation() {
        return navigation;
    }

    /** Fired when the input field must be emptied (wrong or expired code). */
    public LiveData<Event<Boolean>> getClearCode() {
        return clearCode;
    }

    /**
     * The field's text after the view restored its state: remembered, never submitted (a code
     * that was already tried is retried with {@link #onContinue()}).
     */
    public void onCodeRestored(String code) {
        String value = code == null ? "" : code;
        lastCode = value;
        CodeUiState current = current();
        boolean complete = VerifyOtpUseCase.isCompleteCode(value);
        if (current.isCodeComplete() != complete) {
            state.setValue(current.withCodeComplete(complete));
        }
    }

    /** Called on every edit; the code is submitted automatically when it reaches 6 digits. */
    public void onCodeChanged(String code) {
        String value = code == null ? "" : code;
        if (value.equals(lastCode)) {
            // Not an edit (e.g. the same text set again while the view restores its state).
            return;
        }
        lastCode = value;
        CodeUiState current = current();
        boolean complete = VerifyOtpUseCase.isCompleteCode(value);
        CodeUiState updated = current.withCodeComplete(complete);
        if (!value.isEmpty() && current.getErrorMessage() != null && !current.isVerifying()) {
            // The user started typing a new code: the old error no longer applies.
            updated = updated.withErrorMessage(null);
        }
        if (!updated.equals(current)) {
            state.setValue(updated);
        }
        if (complete && !current.isVerifying()) {
            verify(value);
        }
    }

    /** The Continue button or the keyboard's Done action. */
    public void onContinue() {
        if (!current().canSubmit() || lastCode == null) {
            return;
        }
        verify(lastCode);
    }

    public void onResendClicked() {
        CodeUiState current = current();
        if (!current.canResend()) {
            return;
        }
        state.setValue(current.withResending(true).withErrorMessage(null));
        executors.io().execute(() -> {
            Result<OtpRequest> result = requestOtp.execute(phone);
            executors.main().execute(() -> onResendResult(result));
        });
    }

    private void verify(String code) {
        if (current().isBusy()) {
            return;
        }
        state.setValue(current().withVerifying(true).withErrorMessage(null));
        final String challenge = challengeId;
        executors.io().execute(() -> {
            Result<AuthSession> result = verifyOtp.execute(challenge, code);
            executors.main().execute(() -> onVerifyResult(result));
        });
    }

    private void onVerifyResult(Result<AuthSession> result) {
        if (result.isSuccess()) {
            countdown.cancel();
            state.setValue(current().withVerifying(false));
            navigation.setValue(new Event<>(
                    result.getValue().getUser().isOnboardingCompleted()
                            ? CodeDestination.HOME
                            : CodeDestination.CONSENTS));
            return;
        }
        AppError error = result.getError();
        state.setValue(current().withVerifying(false)
                .withErrorMessage(ErrorMessages.forError(error)));
        if (error.hasCode(AppError.CODE_OTP_INVALID)) {
            clearCode.setValue(new Event<>(Boolean.TRUE));
        } else if (error.isRateLimited()) {
            // The digits stay: the user can try them again with Continue.
            blockResendFor(error.getRetryAfterSeconds());
        }
    }

    private void onResendResult(Result<OtpRequest> result) {
        if (result.isSuccess()) {
            challengeId = result.getValue().getChallenge().getChallengeId();
            savedStateHandle.set(ARG_CHALLENGE_ID, challengeId);
            setResendDeadline(
                    deadlineIn(result.getValue().getChallenge().getRetryAfterSeconds()));
            state.setValue(current().withResending(false));
            startCountdown();
            return;
        }
        AppError error = result.getError();
        state.setValue(current().withResending(false)
                .withErrorMessage(ErrorMessages.forError(error)));
        if (error.isRateLimited()) {
            blockResendFor(error.getRetryAfterSeconds());
        }
    }

    /** Rate limited: resending stays blocked for the server's waiting time (or longer). */
    private void blockResendFor(int seconds) {
        long deadline = deadlineIn(seconds);
        if (deadline > resendDeadlineMillis) {
            setResendDeadline(deadline);
            startCountdown();
        }
    }

    private void setResendDeadline(long deadline) {
        resendDeadlineMillis = deadline;
        savedStateHandle.set(KEY_RESEND_DEADLINE, deadline);
    }

    private long deadlineIn(int seconds) {
        return clock.nowMillis() + Math.max(0, seconds) * SECOND_MILLIS;
    }

    private void startCountdown() {
        countdown.start(resendDeadlineMillis, remaining -> {
            CodeUiState current = current();
            if (current.getSecondsUntilResend() != remaining) {
                state.setValue(current.withSecondsUntilResend(remaining));
            }
        });
    }

    @NonNull
    private CodeUiState current() {
        return Objects.requireNonNull(state.getValue(), "State is always initialised");
    }

    private static String requireArg(SavedStateHandle handle, String name) {
        String value = handle.get(name);
        if (value == null) {
            throw new IllegalArgumentException("Missing navigation argument: " + name);
        }
        return value;
    }

    @Override
    protected void onCleared() {
        countdown.cancel();
    }
}
