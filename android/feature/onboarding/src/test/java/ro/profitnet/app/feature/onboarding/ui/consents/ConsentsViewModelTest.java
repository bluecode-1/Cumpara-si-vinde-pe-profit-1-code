package ro.profitnet.app.feature.onboarding.ui.consents;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import androidx.arch.core.executor.testing.InstantTaskExecutorRule;
import androidx.lifecycle.SavedStateHandle;

import java.util.ArrayList;
import java.util.List;

import org.junit.Rule;
import org.junit.Test;

import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.model.ConsentPurpose;
import ro.profitnet.app.feature.onboarding.domain.SaveConsentsUseCase;
import ro.profitnet.app.feature.onboarding.domain.model.ConsentSelection;
import ro.profitnet.app.feature.onboarding.domain.model.LegalDocuments;

public class ConsentsViewModelTest {

    @Rule
    public InstantTaskExecutorRule instantTaskExecutorRule = new InstantTaskExecutorRule();

    private final SaveConsentsUseCase saveConsents = mock(SaveConsentsUseCase.class);
    private final LegalDocuments legal = new LegalDocuments(
            "https://example.test/terms", "https://example.test/privacy", "2026-11");
    private final AppExecutors executors = new AppExecutors(Runnable::run, Runnable::run);

    private ConsentsViewModel viewModel(SavedStateHandle handle) {
        return new ConsentsViewModel(saveConsents, executors, legal, handle);
    }

    private static ConsentsUiState state(ConsentsViewModel viewModel) {
        return viewModel.getState().getValue();
    }

    @Test
    public void nothingIsTickedAndContinueNeedsBothRequiredConsents() {
        ConsentsViewModel viewModel = viewModel(new SavedStateHandle());
        assertEquals(ConsentSelection.none(), state(viewModel).getSelection());
        assertFalse(state(viewModel).canContinue());

        viewModel.onConsentChanged(ConsentPurpose.TERMS, true);
        assertFalse(state(viewModel).canContinue());

        viewModel.onConsentChanged(ConsentPurpose.PRIVACY, true);
        assertTrue(state(viewModel).canContinue());
    }

    @Test
    public void continueWithoutTheRequiredConsentsDoesNothing() {
        ConsentsViewModel viewModel = viewModel(new SavedStateHandle());
        viewModel.onConsentChanged(ConsentPurpose.MARKETING, true);

        viewModel.onContinue();

        verify(saveConsents, never()).execute(any());
    }

    @Test
    public void theSelectionSurvivesProcessDeath() {
        SavedStateHandle handle = new SavedStateHandle();
        ConsentsViewModel before = viewModel(handle);
        before.onConsentChanged(ConsentPurpose.TERMS, true);
        before.onConsentChanged(ConsentPurpose.ANALYTICS, true);

        // A new view model on the restored saved state, as after process death.
        ConsentsViewModel after = viewModel(handle);

        assertEquals(new ConsentSelection(true, false, false, true, false),
                state(after).getSelection());
    }

    @Test
    public void savingSendsTheSelectionAndFiresTheEventOnce() {
        when(saveConsents.execute(any())).thenReturn(Result.success(null));
        ConsentsViewModel viewModel = viewModel(new SavedStateHandle());
        viewModel.onConsentChanged(ConsentPurpose.TERMS, true);
        viewModel.onConsentChanged(ConsentPurpose.PRIVACY, true);
        viewModel.onConsentChanged(ConsentPurpose.AI_PHOTO_PROCESSING, true);

        viewModel.onContinue();

        verify(saveConsents).execute(new ConsentSelection(true, true, false, false, true));
        assertFalse(state(viewModel).isLoading());
        assertTrue(viewModel.getSaved().getValue().getContentIfNotHandled());
        assertNull(viewModel.getSaved().getValue().getContentIfNotHandled());
    }

    @Test
    public void aFailureKeepsTheSelectionAndShowsTheError() {
        when(saveConsents.execute(any())).thenReturn(Result.failure(AppError.network()));
        ConsentsViewModel viewModel = viewModel(new SavedStateHandle());
        viewModel.onConsentChanged(ConsentPurpose.TERMS, true);
        viewModel.onConsentChanged(ConsentPurpose.PRIVACY, true);

        viewModel.onContinue();

        assertEquals(Integer.valueOf(ro.profitnet.app.core.designsystem.R.string.error_network),
                state(viewModel).getErrorMessage());
        assertTrue(state(viewModel).getSelection().hasRequired());
        assertTrue(state(viewModel).canContinue());
        assertNull(viewModel.getSaved().getValue());
    }

    @Test
    public void aResultArrivingAfterTheScreenIsGoneIsIgnored() {
        List<Runnable> io = new ArrayList<>();
        when(saveConsents.execute(any())).thenReturn(Result.success(null));
        ConsentsViewModel viewModel = new ConsentsViewModel(saveConsents,
                new AppExecutors(io::add, Runnable::run), legal, new SavedStateHandle());
        viewModel.onConsentChanged(ConsentPurpose.TERMS, true);
        viewModel.onConsentChanged(ConsentPurpose.PRIVACY, true);
        viewModel.onContinue();

        viewModel.onCleared();
        io.remove(0).run();

        verify(saveConsents, never()).execute(any());
        assertNull(viewModel.getSaved().getValue());
    }

    @Test
    public void legalDocumentAddressesComeFromTheBuildConfiguration() {
        ConsentsViewModel viewModel = viewModel(new SavedStateHandle());

        assertEquals("https://example.test/terms", viewModel.getTermsUrl());
        assertEquals("https://example.test/privacy", viewModel.getPrivacyUrl());
    }
}
