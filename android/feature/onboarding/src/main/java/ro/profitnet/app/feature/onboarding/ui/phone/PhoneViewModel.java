package ro.profitnet.app.feature.onboarding.ui.phone;

import androidx.annotation.NonNull;
import androidx.annotation.StringRes;
import androidx.lifecycle.LiveData;
import androidx.lifecycle.MutableLiveData;
import androidx.lifecycle.SavedStateHandle;
import androidx.lifecycle.ViewModel;

import javax.inject.Inject;

import dagger.hilt.android.lifecycle.HiltViewModel;
import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.Clock;
import ro.profitnet.app.core.common.Event;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.designsystem.ErrorMessages;
import ro.profitnet.app.feature.onboarding.R;
import ro.profitnet.app.feature.onboarding.domain.GetOnboardingProgressUseCase;
import ro.profitnet.app.feature.onboarding.domain.OnboardingErrors;
import ro.profitnet.app.feature.onboarding.domain.RequestOtpUseCase;
import ro.profitnet.app.feature.onboarding.domain.model.OtpRequest;
import ro.profitnet.app.feature.onboarding.ui.PhoneFormatter;
import ro.profitnet.app.feature.onboarding.ui.code.Countdown;

/**
 * The phone screen. A rate-limit answer disables "Send the code" until the server's waiting
 * time has passed (docs/06-flux-onboarding.md, 7.3); the deadline survives process death.
 */
@HiltViewModel
public class PhoneViewModel extends ViewModel {

    /** Saved state: end of a rate limit (epoch milliseconds). */
    static final String KEY_RETRY_DEADLINE = "retryDeadlineMillis";

    private static final long SECOND_MILLIS = 1000L;

    private final RequestOtpUseCase requestOtp;
    private final AppExecutors executors;
    private final Countdown countdown;
    private final Clock clock;
    private final SavedStateHandle savedStateHandle;

    private final MutableLiveData<PhoneUiState> state =
            new MutableLiveData<>(PhoneUiState.initial());
    private final MutableLiveData<Event<CodeSent>> codeSent = new MutableLiveData<>();
    private final MutableLiveData<Event<String>> prefill = new MutableLiveData<>();

    @Inject
    public PhoneViewModel(RequestOtpUseCase requestOtp,
            GetOnboardingProgressUseCase getProgress, AppExecutors executors,
            Countdown countdown, Clock clock, SavedStateHandle savedStateHandle) {
        this.requestOtp = requestOtp;
        this.executors = executors;
        this.countdown = countdown;
        this.clock = clock;
        this.savedStateHandle = savedStateHandle;
        Long deadline = savedStateHandle.get(KEY_RETRY_DEADLINE);
        if (deadline != null && deadline > clock.nowMillis()) {
            startCountdown(deadline);
        }
        // Offer the number entered in an earlier, interrupted attempt.
        executors.io().execute(() -> {
            String national = PhoneFormatter.nationalPart(getProgress.execute().getPhone());
            if (national != null) {
                executors.main().execute(() -> prefill.setValue(new Event<>(national)));
            }
        });
    }

    public LiveData<PhoneUiState> getState() {
        return state;
    }

    /** Fired once when the code was sent. */
    public LiveData<Event<CodeSent>> getCodeSent() {
        return codeSent;
    }

    /** National part of a previously entered number, to prefill an empty field. */
    public LiveData<Event<String>> getPrefill() {
        return prefill;
    }

    public void onPhoneEdited() {
        PhoneUiState current = current();
        if (current.getErrorMessage() != null && !current.isLoading()
                && current.getSecondsUntilRetry() == 0) {
            state.setValue(PhoneUiState.initial());
        }
    }

    public void onSubmit(String phoneInput) {
        PhoneUiState current = current();
        if (!current.canSubmit()) {
            return;
        }
        state.setValue(new PhoneUiState(true, null));
        executors.io().execute(() -> {
            Result<OtpRequest> result = requestOtp.execute(phoneInput);
            executors.main().execute(() -> onResult(result));
        });
    }

    private void onResult(Result<OtpRequest> result) {
        if (result.isSuccess()) {
            OtpRequest request = result.getValue();
            state.setValue(PhoneUiState.initial());
            codeSent.setValue(new Event<>(new CodeSent(request.getPhone(),
                    request.getChallenge().getChallengeId(),
                    request.getChallenge().getRetryAfterSeconds())));
            return;
        }
        AppError error = result.getError();
        state.setValue(new PhoneUiState(false, messageFor(error)));
        if (error.isRateLimited()) {
            long deadline = clock.nowMillis() + error.getRetryAfterSeconds() * SECOND_MILLIS;
            savedStateHandle.set(KEY_RETRY_DEADLINE, deadline);
            startCountdown(deadline);
        }
    }

    private void startCountdown(long deadline) {
        countdown.start(deadline, remaining -> {
            PhoneUiState current = current();
            if (current.getSecondsUntilRetry() != remaining) {
                state.setValue(current.withSecondsUntilRetry(remaining));
            }
        });
    }

    @NonNull
    private PhoneUiState current() {
        PhoneUiState value = state.getValue();
        return value == null ? PhoneUiState.initial() : value;
    }

    @StringRes
    private static int messageFor(AppError error) {
        if (error.hasCode(OnboardingErrors.PHONE_INVALID)) {
            return R.string.phone_error_invalid;
        }
        return ErrorMessages.forError(error);
    }

    @Override
    protected void onCleared() {
        countdown.cancel();
    }
}
