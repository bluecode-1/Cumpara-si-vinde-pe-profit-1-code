package ro.profitnet.app.feature.onboarding.ui.location;

import androidx.annotation.Nullable;
import androidx.annotation.StringRes;

import java.util.Objects;

/** Immutable state of the location screen. */
public final class LocationUiState {

    private final boolean loading;
    @Nullable
    @StringRes
    private final Integer message;
    private final boolean openSettingsOffered;

    public LocationUiState(boolean loading, @Nullable @StringRes Integer message) {
        this(loading, message, false);
    }

    public LocationUiState(boolean loading, @Nullable @StringRes Integer message,
            boolean openSettingsOffered) {
        this.loading = loading;
        this.message = message;
        this.openSettingsOffered = openSettingsOffered;
    }

    public static LocationUiState initial() {
        return new LocationUiState(false, null, false);
    }

    /** The permission was refused for good: offer the app's system settings. */
    public boolean isOpenSettingsOffered() {
        return openSettingsOffered;
    }

    public boolean isLoading() {
        return loading;
    }

    /**
     * Notice shown under the buttons: permission denied ({@code location_denied}), location
     * unavailable ({@code location_unavailable}) or a server error.
     */
    @Nullable
    @StringRes
    public Integer getMessage() {
        return message;
    }

    @Override
    public boolean equals(Object o) {
        if (this == o) {
            return true;
        }
        if (!(o instanceof LocationUiState)) {
            return false;
        }
        LocationUiState other = (LocationUiState) o;
        return loading == other.loading && openSettingsOffered == other.openSettingsOffered
                && Objects.equals(message, other.message);
    }

    @Override
    public int hashCode() {
        return Objects.hash(loading, message, openSettingsOffered);
    }
}
