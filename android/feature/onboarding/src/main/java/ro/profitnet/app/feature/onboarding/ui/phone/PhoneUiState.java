package ro.profitnet.app.feature.onboarding.ui.phone;

import androidx.annotation.Nullable;
import androidx.annotation.StringRes;

import java.util.Objects;

/** Immutable state of the phone screen. */
public final class PhoneUiState {

    private final boolean loading;
    @Nullable
    @StringRes
    private final Integer errorMessage;
    private final int secondsUntilRetry;

    public PhoneUiState(boolean loading, @Nullable @StringRes Integer errorMessage) {
        this(loading, errorMessage, 0);
    }

    public PhoneUiState(boolean loading, @Nullable @StringRes Integer errorMessage,
            int secondsUntilRetry) {
        this.loading = loading;
        this.errorMessage = errorMessage;
        this.secondsUntilRetry = Math.max(0, secondsUntilRetry);
    }

    public static PhoneUiState initial() {
        return new PhoneUiState(false, null, 0);
    }

    public boolean isLoading() {
        return loading;
    }

    /** String resource of the error under the field, or {@code null} for none. */
    @Nullable
    @StringRes
    public Integer getErrorMessage() {
        return errorMessage;
    }

    /** Seconds left of a rate limit; 0 when a code may be requested. */
    public int getSecondsUntilRetry() {
        return secondsUntilRetry;
    }

    /** "Send the code" is disabled while loading and while a rate limit lasts. */
    public boolean canSubmit() {
        return !loading && secondsUntilRetry == 0;
    }

    PhoneUiState withSecondsUntilRetry(int value) {
        return new PhoneUiState(loading, errorMessage, value);
    }

    @Override
    public boolean equals(Object o) {
        if (this == o) {
            return true;
        }
        if (!(o instanceof PhoneUiState)) {
            return false;
        }
        PhoneUiState other = (PhoneUiState) o;
        return loading == other.loading && secondsUntilRetry == other.secondsUntilRetry
                && Objects.equals(errorMessage, other.errorMessage);
    }

    @Override
    public int hashCode() {
        return Objects.hash(loading, errorMessage, secondsUntilRetry);
    }

    @Override
    public String toString() {
        return "PhoneUiState{loading=" + loading + ", errorMessage=" + errorMessage
                + ", secondsUntilRetry=" + secondsUntilRetry + '}';
    }
}
