package ro.profitnet.app.feature.onboarding.ui.name;

import static org.junit.Assert.assertEquals;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import androidx.arch.core.executor.testing.InstantTaskExecutorRule;

import java.util.Collections;

import org.junit.Rule;
import org.junit.Test;

import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.feature.onboarding.R;
import ro.profitnet.app.feature.onboarding.domain.OnboardingErrors;
import ro.profitnet.app.feature.onboarding.domain.SaveDisplayNameUseCase;

/** Spec 7.8: a server-side validation error on displayName shows the length rule. */
public class NameViewModelTest {

    @Rule
    public InstantTaskExecutorRule instantTaskExecutorRule = new InstantTaskExecutorRule();

    private final SaveDisplayNameUseCase saveDisplayName = mock(SaveDisplayNameUseCase.class);
    private final NameViewModel viewModel = new NameViewModel(saveDisplayName,
            new AppExecutors(Runnable::run, Runnable::run));

    private Integer messageFor(AppError error) {
        when(saveDisplayName.execute(anyString())).thenReturn(Result.failure(error));
        viewModel.onSubmit("Ioana");
        return viewModel.getState().getValue().getErrorMessage();
    }

    @Test
    public void localValidationShowsTheLengthRule() {
        assertEquals(Integer.valueOf(R.string.name_error_length),
                messageFor(AppError.local(OnboardingErrors.NAME_INVALID)));
    }

    @Test
    public void serverValidationOfTheNameShowsTheLengthRule() {
        assertEquals(Integer.valueOf(R.string.name_error_length),
                messageFor(new AppError(AppError.CODE_VALIDATION_FAILED, 400, 0,
                        Collections.singletonMap("displayName",
                                Collections.singletonList("too long")))));
    }

    @Test
    public void otherValidationErrorsShowTheGenericValidationText() {
        assertEquals(Integer.valueOf(ro.profitnet.app.core.designsystem.R.string.error_validation),
                messageFor(new AppError(AppError.CODE_VALIDATION_FAILED, 422, 0,
                        Collections.singletonMap("locale",
                                Collections.singletonList("unsupported")))));
    }

    @Test
    public void sessionExpiredHasItsOwnText() {
        assertEquals(
                Integer.valueOf(ro.profitnet.app.core.designsystem.R.string.error_session_expired),
                messageFor(new AppError(AppError.CODE_UNAUTHORIZED, 401)));
    }
}
