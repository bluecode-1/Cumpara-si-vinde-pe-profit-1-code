package ro.profitnet.app.core.security;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

import org.junit.Test;

public class SessionManagerTest {

    private static final class InMemoryTokenStore implements TokenStore {
        private StoredSession session;
        int saves;

        @Override
        public StoredSession load() {
            return session;
        }

        boolean failSaves;

        @Override
        public boolean save(StoredSession newSession) {
            saves++;
            if (failSaves) {
                session = null;
                return false;
            }
            session = newSession;
            return true;
        }

        @Override
        public void clear() {
            session = null;
        }
    }

    private static final long NOW = 1_000_000L;

    private final InMemoryTokenStore store = new InMemoryTokenStore();
    private final AtomicLong now = new AtomicLong(NOW);
    private final SessionManager manager = new SessionManager(store, now::get);
    private final AtomicInteger expiredCalls = new AtomicInteger();

    private void listen() {
        manager.addSessionExpiredListener(expiredCalls::incrementAndGet);
    }

    @Test
    public void noSessionInitially() {
        assertFalse(manager.hasSession());
        assertNull(manager.getAccessToken());
        assertNull(manager.getRefreshToken());
        assertFalse(manager.snapshot().hasSession());
    }

    @Test
    public void saveTokensCreatesSession() {
        manager.saveTokens("a", "r", 900);

        assertTrue(manager.hasSession());
        assertEquals("a", manager.getAccessToken());
        assertEquals("r", manager.getRefreshToken());
    }

    @Test
    public void pairAndExpiryAreStoredAsOneValueInOneWrite() {
        manager.saveTokens("a", "r", 900);

        assertEquals(1, store.saves);
        assertEquals(new StoredSession("a", "r", NOW + 900_000L), store.load());
    }

    @Test
    public void expiryIsKeptAsAMomentInTime() {
        manager.saveTokens("a", "r", 900);
        SessionManager.Snapshot snapshot = manager.snapshot();

        assertFalse(snapshot.expiresWithin(60_000L, NOW));
        assertFalse(snapshot.expiresWithin(60_000L, NOW + 840_000L));
        assertTrue(snapshot.expiresWithin(60_000L, NOW + 840_001L));
        assertTrue(snapshot.expiresWithin(60_000L, NOW + 2_000_000L));
    }

    @Test
    public void unknownExpiryNeverCountsAsExpiring() {
        manager.saveTokens("a", "r", 0);

        assertEquals(StoredSession.EXPIRY_UNKNOWN, store.load().getExpiresAtMillis());
        assertFalse(manager.snapshot().expiresWithin(60_000L, Long.MAX_VALUE / 2));
        assertFalse(new SessionManager(new InMemoryTokenStore()).snapshot()
                .expiresWithin(60_000L, NOW));
    }

    @Test
    public void expireClearsTokensAndNotifiesListeners() {
        listen();
        manager.saveTokens("a", "r", 900);

        manager.expire();

        assertFalse(manager.hasSession());
        assertNull(manager.getAccessToken());
        assertEquals(1, expiredCalls.get());
    }

    @Test
    public void clearDoesNotNotifyListeners() {
        listen();
        manager.saveTokens("a", "r", 900);

        manager.clear();

        assertFalse(manager.hasSession());
        assertEquals(0, expiredCalls.get());
    }

    @Test
    public void removedListenerIsNotNotified() {
        SessionManager.SessionExpiredListener listener = expiredCalls::incrementAndGet;
        manager.addSessionExpiredListener(listener);
        manager.removeSessionExpiredListener(listener);

        manager.expire();

        assertEquals(0, expiredCalls.get());
    }

    @Test
    public void refreshResultIsStoredWhenTheSessionIsUnchanged() {
        manager.saveTokens("a", "r", 900);
        SessionManager.Snapshot before = manager.snapshot();
        now.set(NOW + 5_000L);

        assertTrue(manager.replaceTokens(before, "a2", "r2", 600));

        assertEquals(new StoredSession("a2", "r2", NOW + 5_000L + 600_000L), store.load());
    }

    @Test
    public void refreshStartedBeforeSignOutCannotRestoreTheSession() {
        manager.saveTokens("a", "r", 900);
        SessionManager.Snapshot before = manager.snapshot();

        manager.clear();

        assertFalse(manager.replaceTokens(before, "a2", "r2", 900));
        assertFalse(manager.hasSession());
        assertNull(store.load());
    }

    @Test
    public void refreshStartedBeforeExpiryCannotRestoreTheSession() {
        manager.saveTokens("a", "r", 900);
        SessionManager.Snapshot before = manager.snapshot();

        manager.expire();

        assertFalse(manager.replaceTokens(before, "a2", "r2", 900));
        assertFalse(manager.hasSession());
    }

    @Test
    public void refreshOfAnEarlierSessionCannotOverwriteANewSignIn() {
        manager.saveTokens("a", "r", 900);
        SessionManager.Snapshot before = manager.snapshot();
        manager.clear();
        manager.saveTokens("b", "rb", 900);

        assertFalse(manager.replaceTokens(before, "a2", "r2", 900));

        assertEquals("b", manager.getAccessToken());
        assertEquals("rb", manager.getRefreshToken());
    }

    @Test
    public void rejectionOfAnEarlierSessionDoesNotEndANewOne() {
        listen();
        manager.saveTokens("a", "r", 900);
        SessionManager.Snapshot before = manager.snapshot();
        manager.clear();
        manager.saveTokens("b", "rb", 900);

        assertFalse(manager.expire(before));

        assertTrue(manager.hasSession());
        assertEquals(0, expiredCalls.get());
    }

    @Test
    public void rejectionOfTheCurrentSessionEndsItOnce() {
        listen();
        manager.saveTokens("a", "r", 900);
        SessionManager.Snapshot current = manager.snapshot();

        assertTrue(manager.expire(current));
        assertFalse(manager.expire(current));

        assertFalse(manager.hasSession());
        assertEquals(1, expiredCalls.get());
    }

    @Test
    public void expireIfAccessTokenOnlyEndsTheSessionThatTokenBelongsTo() {
        listen();
        manager.saveTokens("a", "r", 900);

        assertFalse(manager.expireIfAccessToken("some-older-token"));
        assertTrue(manager.hasSession());

        assertTrue(manager.expireIfAccessToken("a"));
        assertFalse(manager.hasSession());
        assertFalse(manager.expireIfAccessToken("a"));
        assertEquals(1, expiredCalls.get());
    }

    @Test
    public void aSessionThatCannotBeStoredIsNotKeptAnywhere() {
        listen();
        store.failSaves = true;

        assertFalse(manager.saveTokens("a", "r", 900));

        assertFalse(manager.hasSession());
        // A failed sign-in is reported to the caller, not as an expiry.
        assertEquals(0, expiredCalls.get());
    }

    @Test
    public void refreshedTokensThatCannotBeStoredEndTheSession() {
        listen();
        manager.saveTokens("a", "r", 900);
        SessionManager.Snapshot before = manager.snapshot();
        store.failSaves = true;

        assertFalse(manager.replaceTokens(before, "a2", "r2", 900));

        assertFalse(manager.hasSession());
        assertEquals(1, expiredCalls.get());
        // The session has ended: a late rejection of the old one changes nothing.
        assertFalse(manager.expire(before));
        assertEquals(1, expiredCalls.get());
    }
}
