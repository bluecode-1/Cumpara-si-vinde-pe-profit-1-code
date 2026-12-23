package ro.profitnet.app;

import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.model.User;

/** The signed-in user as the server knows it ({@code GET /me}); blocking. */
public interface ServerProfileSource {

    Result<User> fetchProfile();
}
