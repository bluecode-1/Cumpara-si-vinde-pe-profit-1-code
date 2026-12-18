package ro.profitnet.app.feature.home.domain;

import androidx.annotation.Nullable;

import javax.inject.Inject;

import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.model.User;

/**
 * Name for the greeting: the one saved on this device is shown at once, then the one on the
 * server replaces it once loaded (and is saved for the next time). Blocking; call it off the
 * main thread.
 */
public class GetDisplayNameUseCase {

    private final HomeRepository repository;

    @Inject
    public GetDisplayNameUseCase(HomeRepository repository) {
        this.repository = repository;
    }

    /** The name saved on this device; empty if there is none. */
    public String cached() {
        return trimmedOrEmpty(repository.getCachedDisplayName());
    }

    /**
     * The name on the server, saved on this device when it differs from the saved one.
     *
     * @return {@code null} if the server could not be reached or has no name.
     */
    @Nullable
    public String fromServer() {
        Result<User> me = repository.getMe();
        if (me.isFailure()) {
            return null;
        }
        String name = trimmedOrEmpty(me.getValue().getDisplayName());
        if (name.isEmpty()) {
            return null;
        }
        if (!name.equals(cached())) {
            repository.cacheDisplayName(name);
        }
        return name;
    }

    private static String trimmedOrEmpty(@Nullable String name) {
        return name == null ? "" : name.trim();
    }
}
