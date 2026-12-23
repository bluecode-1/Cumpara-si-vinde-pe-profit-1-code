package ro.profitnet.app.core.model;

import java.util.Objects;

/**
 * Result of a successful code verification: tokens plus the account. Whether onboarding is still
 * to be done is read from {@link User#isOnboardingCompleted()}.
 */
public final class AuthSession {

    private final TokenPair tokens;
    private final User user;

    public AuthSession(TokenPair tokens, User user) {
        this.tokens = Objects.requireNonNull(tokens, "tokens");
        this.user = Objects.requireNonNull(user, "user");
    }

    public TokenPair getTokens() {
        return tokens;
    }

    public User getUser() {
        return user;
    }
}
