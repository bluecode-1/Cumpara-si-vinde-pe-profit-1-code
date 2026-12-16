package ro.profitnet.app.feature.onboarding.ui.phone;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import androidx.arch.core.executor.testing.InstantTaskExecutorRule;
import androidx.lifecycle.SavedStateHandle;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;
import java.util.Queue;
import java.util.concurrent.atomic.AtomicLong;

import org.junit.Before;
import org.junit.Rule;
import org.junit.Test;

import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.model.OtpChallenge;
import ro.profitnet.app.feature.onboarding.R;
import ro.profitnet.app.feature.onboarding.domain.GetOnboardingProgressUseCase;
import ro.profitnet.app.feature.onboarding.domain.OnboardingErrors;
import ro.profitnet.app.feature.onboarding.domain.RequestOtpUseCase;
import ro.profitnet.app.feature.onboarding.domain.model.OnboardingProgress;
import ro.profitnet.app.feature.onboarding.domain.model.OnboardingStep;
import ro.profitnet.app.feature.onboarding.domain.model.OtpRequest;
import ro.profitnet.app.feature.onboarding.ui.code.Countdown;

public class PhoneViewModelTest {

    private static final String PHONE = "+40712345678";

    @Rule
    public InstantTaskExecutorRule instantTaskExecutorRule = new InstantTaskExecutorRule();

    private final RequestOtpUseCase requestOtp = mock(RequestOtpUseCase.class);
    private final GetOnboardingProgressUseCase getProgress =
            mock(GetOnboardingProgressUseCase.class);
    private final AppExecutors direct = new AppExecutors(Runnable::run, Runnable::run);

    @Before
    public void setUp() {
        when(getProgress.execute()).thenReturn(OnboardingProgress.initial());
    }

    private final AtomicLong now = new AtomicLong(1_700_000_000_000L);
    private final SavedStateHandle savedState = new SavedStateHandle();

    /** Countdown driven by the test; it reads the same fake clock. */
    private final class FakeCountdown implements Countdown {
        private Listener listener;
        private long deadline;

        @Override
        public void start(long deadlineMillis, Listener newListener) {
            listener = newListener;
            deadline = deadlineMillis;
            newListener.onTick(Countdown.secondsUntil(deadlineMillis, now.get()));
        }

        @Override
        public void cancel() {
            listener = null;
        }

        void advance(int seconds) {
            now.addAndGet(seconds * 1000L);
            if (listener != null) {
                listener.onTick(Countdown.secondsUntil(deadline, now.get()));
            }
        }
    }

    private final FakeCountdown countdown = new FakeCountdown();

    private PhoneViewModel createViewModel(AppExecutors executors) {
        return new PhoneViewModel(requestOtp, getProgress, executors, countdown, now::get,
                savedState);
    }

    private PhoneViewModel createViewModel() {
        return createViewModel(direct);
    }

    @Test
    public void startsIdleWithoutError() {
        PhoneViewModel viewModel = createViewModel();

        assertEquals(PhoneUiState.initial(), viewModel.getState().getValue());
        assertNull(viewModel.getCodeSent().getValue());
        assertNull(viewModel.getPrefill().getValue());
    }

    @Test
    public void successEmitsNavigationWithNormalizedPhoneAndChallenge() {
        when(requestOtp.execute("0712 345 678")).thenReturn(Result.success(
                new OtpRequest(PHONE, new OtpChallenge("challenge-1", 30))));
        PhoneViewModel viewModel = createViewModel();

        viewModel.onSubmit("0712 345 678");

        assertEquals(new PhoneUiState(false, null), viewModel.getState().getValue());
        CodeSent event = viewModel.getCodeSent().getValue().getContentIfNotHandled();
        assertEquals(PHONE, event.getPhone());
        assertEquals("challenge-1", event.getChallengeId());
        assertEquals(30, event.getRetryAfterSeconds());
        // One-shot: not delivered again after e.g. a rotation.
        assertNull(viewModel.getCodeSent().getValue().getContentIfNotHandled());
    }

    @Test
    public void showsLoadingWhileTheRequestIsRunning() {
        Queue<Runnable> pendingIo = new ArrayDeque<>();
        when(requestOtp.execute(anyString())).thenReturn(Result.success(
                new OtpRequest(PHONE, new OtpChallenge("challenge-1", 30))));
        PhoneViewModel viewModel =
                createViewModel(new AppExecutors(pendingIo::add, Runnable::run));
        pendingIo.remove().run(); // progress lookup from the constructor

        List<PhoneUiState> states = new ArrayList<>();
        viewModel.getState().observeForever(states::add);
        viewModel.onSubmit("0712345678");

        assertTrue(viewModel.getState().getValue().isLoading());
        // A second tap while loading is ignored.
        viewModel.onSubmit("0712345678");
        assertEquals(1, pendingIo.size());

        pendingIo.remove().run();

        assertFalse(viewModel.getState().getValue().isLoading());
        verify(requestOtp, times(1)).execute("0712345678");
        assertEquals(3, states.size()); // initial, loading, done
    }

    @Test
    public void invalidPhoneShowsValidationError() {
        when(requestOtp.execute("12345")).thenReturn(
                Result.failure(AppError.local(OnboardingErrors.PHONE_INVALID)));
        PhoneViewModel viewModel = createViewModel();

        viewModel.onSubmit("12345");

        assertEquals(new PhoneUiState(false, R.string.phone_error_invalid),
                viewModel.getState().getValue());
        assertNull(viewModel.getCodeSent().getValue());
    }

    @Test
    public void networkErrorShowsConnectionMessage() {
        when(requestOtp.execute(anyString())).thenReturn(Result.failure(AppError.network()));
        PhoneViewModel viewModel = createViewModel();

        viewModel.onSubmit("0712345678");

        assertEquals(Integer.valueOf(ro.profitnet.app.core.designsystem.R.string.error_network),
                viewModel.getState().getValue().getErrorMessage());
        assertFalse(viewModel.getState().getValue().isLoading());
        assertNull(viewModel.getCodeSent().getValue());
    }

    @Test
    public void rateLimitShowsMessageAndDisablesSendingUntilTheWaitingTimeHasPassed() {
        when(requestOtp.execute(anyString())).thenReturn(Result.failure(
                new AppError(AppError.CODE_RATE_LIMITED, 429, 40, null)));
        PhoneViewModel viewModel = createViewModel();

        viewModel.onSubmit("0712345678");

        PhoneUiState state = viewModel.getState().getValue();
        assertEquals(
                Integer.valueOf(ro.profitnet.app.core.designsystem.R.string.error_rate_limited),
                state.getErrorMessage());
        assertEquals(40, state.getSecondsUntilRetry());
        assertFalse(state.canSubmit());

        // Blocked: no second request, and editing does not lift the block.
        viewModel.onPhoneEdited();
        viewModel.onSubmit("0712345678");
        verify(requestOtp, times(1)).execute(anyString());

        countdown.advance(39);
        assertFalse(viewModel.getState().getValue().canSubmit());
        countdown.advance(1);
        assertTrue(viewModel.getState().getValue().canSubmit());
    }

    @Test
    public void rateLimitWithoutAWaitingTimeBlocksForSixtySeconds() {
        when(requestOtp.execute(anyString())).thenReturn(Result.failure(AppError.unknown(429)));
        PhoneViewModel viewModel = createViewModel();

        viewModel.onSubmit("0712345678");

        assertEquals(60, viewModel.getState().getValue().getSecondsUntilRetry());
    }

    @Test
    public void rateLimitSurvivesProcessDeath() {
        when(requestOtp.execute(anyString())).thenReturn(Result.failure(
                new AppError(AppError.CODE_RATE_LIMITED, 429, 40, null)));
        createViewModel().onSubmit("0712345678");
        now.addAndGet(15_000L);

        PhoneViewModel restored = createViewModel();

        assertEquals(25, restored.getState().getValue().getSecondsUntilRetry());
        assertFalse(restored.getState().getValue().canSubmit());
    }

    @Test
    public void serverErrorShowsServerMessage() {
        when(requestOtp.execute(anyString())).thenReturn(Result.failure(AppError.unknown(500)));
        PhoneViewModel viewModel = createViewModel();

        viewModel.onSubmit("0712345678");

        assertEquals(Integer.valueOf(ro.profitnet.app.core.designsystem.R.string.error_server),
                viewModel.getState().getValue().getErrorMessage());
    }

    @Test
    public void unknownClientErrorShowsGenericMessage() {
        when(requestOtp.execute(anyString())).thenReturn(Result.failure(AppError.unknown(404)));
        PhoneViewModel viewModel = createViewModel();

        viewModel.onSubmit("0712345678");

        assertEquals(Integer.valueOf(ro.profitnet.app.core.designsystem.R.string.error_generic),
                viewModel.getState().getValue().getErrorMessage());
    }

    @Test
    public void editingClearsTheError() {
        when(requestOtp.execute(anyString())).thenReturn(
                Result.failure(AppError.local(OnboardingErrors.PHONE_INVALID)));
        PhoneViewModel viewModel = createViewModel();
        viewModel.onSubmit("1");

        viewModel.onPhoneEdited();

        assertEquals(PhoneUiState.initial(), viewModel.getState().getValue());
    }

    @Test
    public void prefillsNationalPartOfPreviouslyEnteredNumber() {
        when(getProgress.execute()).thenReturn(
                new OnboardingProgress(OnboardingStep.CODE, PHONE, null));

        PhoneViewModel viewModel = createViewModel();

        assertEquals("712345678", viewModel.getPrefill().getValue().getContentIfNotHandled());
    }
}
