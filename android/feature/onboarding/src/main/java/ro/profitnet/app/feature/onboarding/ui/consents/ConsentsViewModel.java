package ro.profitnet.app.feature.onboarding.ui.consents;

import androidx.annotation.NonNull;
import androidx.lifecycle.LiveData;
import androidx.lifecycle.MutableLiveData;
import androidx.lifecycle.SavedStateHandle;
import androidx.lifecycle.ViewModel;

import javax.inject.Inject;

import dagger.hilt.android.lifecycle.HiltViewModel;
import ro.profitnet.app.core.common.AppExecutors;
import ro.profitnet.app.core.common.BackgroundTasks;
import ro.profitnet.app.core.common.Event;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.designsystem.ErrorMessages;
import ro.profitnet.app.core.model.ConsentPurpose;
import ro.profitnet.app.feature.onboarding.domain.SaveConsentsUseCase;
import ro.profitnet.app.feature.onboarding.domain.model.ConsentSelection;
import ro.profitnet.app.feature.onboarding.domain.model.LegalDocuments;

/**
 * The consents screen. The ticked boxes are kept in the {@link SavedStateHandle}, so they
 * survive process death as well as rotation.
 */
@HiltViewModel
public class ConsentsViewModel extends ViewModel {

    /** Saved state: the ticked boxes, in the order of {@link #savedState}. */
    static final String KEY_SELECTION = "consentSelection";

    private final SaveConsentsUseCase saveConsents;
    private final LegalDocuments legalDocuments;
    private final SavedStateHandle savedStateHandle;
    private final BackgroundTasks tasks;

    private final MutableLiveData<ConsentsUiState> state;
    private final MutableLiveData<Event<Boolean>> saved = new MutableLiveData<>();

    @Inject
    public ConsentsViewModel(SaveConsentsUseCase saveConsents, AppExecutors executors,
            LegalDocuments legalDocuments, SavedStateHandle savedStateHandle) {
        this.saveConsents = saveConsents;
        this.legalDocuments = legalDocuments;
        this.savedStateHandle = savedStateHandle;
        this.tasks = new BackgroundTasks(executors);
        this.state = new MutableLiveData<>(new ConsentsUiState(
                restore(savedStateHandle.get(KEY_SELECTION)), false, null));
    }

    /** Address of the Terms and conditions, opened from the Terms row. */
    public String getTermsUrl() {
        return legalDocuments.getTermsUrl();
    }

    /** Address of the Privacy policy, opened from the Privacy row. */
    public String getPrivacyUrl() {
        return legalDocuments.getPrivacyUrl();
    }

    public LiveData<ConsentsUiState> getState() {
        return state;
    }

    /** Fired once when the consents were saved. */
    public LiveData<Event<Boolean>> getSaved() {
        return saved;
    }

    public void onConsentChanged(ConsentPurpose purpose, boolean granted) {
        ConsentsUiState current = current();
        ConsentSelection selection = current.getSelection();
        ConsentSelection updated;
        switch (purpose) {
            case TERMS:
                updated = selection.withTerms(granted);
                break;
            case PRIVACY:
                updated = selection.withPrivacy(granted);
                break;
            case MARKETING:
                updated = selection.withMarketing(granted);
                break;
            case ANALYTICS:
                updated = selection.withAnalytics(granted);
                break;
            case AI_PHOTO_PROCESSING:
                updated = selection.withAiPhotoProcessing(granted);
                break;
            default:
                // LOCATION is asked on the location screen.
                return;
        }
        if (!updated.equals(selection)) {
            savedStateHandle.set(KEY_SELECTION, savedState(updated));
            state.setValue(new ConsentsUiState(updated, current.isLoading(),
                    current.getErrorMessage()));
        }
    }

    public void onContinue() {
        ConsentsUiState current = current();
        if (!current.canContinue()) {
            return;
        }
        ConsentSelection selection = current.getSelection();
        state.setValue(new ConsentsUiState(selection, true, null));
        tasks.run(() -> saveConsents.execute(selection), this::onResult);
    }

    private void onResult(Result<Void> result) {
        ConsentSelection selection = current().getSelection();
        if (result.isSuccess()) {
            state.setValue(new ConsentsUiState(selection, false, null));
            saved.setValue(new Event<>(Boolean.TRUE));
        } else {
            state.setValue(new ConsentsUiState(selection, false,
                    ErrorMessages.forError(result.getError())));
        }
    }

    @NonNull
    private ConsentsUiState current() {
        ConsentsUiState value = state.getValue();
        return value == null ? ConsentsUiState.initial() : value;
    }

    private static boolean[] savedState(ConsentSelection selection) {
        return new boolean[] {selection.isTerms(), selection.isPrivacy(), selection.isMarketing(),
                selection.isAnalytics(), selection.isAiPhotoProcessing()};
    }

    private static ConsentSelection restore(boolean[] saved) {
        if (saved == null || saved.length != 5) {
            return ConsentSelection.none();
        }
        return new ConsentSelection(saved[0], saved[1], saved[2], saved[3], saved[4]);
    }

    @Override
    protected void onCleared() {
        tasks.cancel();
    }
}
