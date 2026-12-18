package ro.profitnet.app.core.security;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import android.content.Context;
import android.content.SharedPreferences;

import androidx.test.core.app.ApplicationProvider;

import java.security.GeneralSecurityException;
import java.security.ProviderException;
import java.util.ArrayList;
import java.util.List;

import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;

import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;

import ro.profitnet.app.core.common.diagnostics.AppLogger;

/**
 * How the store behaves when the Keystore misbehaves, with a software AES key standing in for the
 * Keystore key (Robolectric has no AndroidKeyStore). The real Keystore is covered by the device
 * test KeystoreTokenStoreTest.
 */
@RunWith(RobolectricTestRunner.class)
public class KeystoreTokenStoreFailureTest {

    /** A software key that can be told to fail like a broken Keystore. */
    private static final class TestKey implements KeystoreTokenStore.SessionKey {
        private SecretKey key;
        RuntimeException failWith;
        int deletions;

        @Override
        public SecretKey getOrCreate() throws GeneralSecurityException {
            if (failWith != null) {
                throw failWith;
            }
            if (key == null) {
                KeyGenerator generator = KeyGenerator.getInstance("AES");
                generator.init(256);
                key = generator.generateKey();
            }
            return key;
        }

        @Override
        public void delete() {
            deletions++;
            key = null;
        }
    }

    private final List<String> errors = new ArrayList<>();
    private final AppLogger logger = new AppLogger() {
        @Override
        public void info(String tag, String message) {
        }

        @Override
        public void warn(String tag, String message) {
        }

        @Override
        public void error(String tag, String message, Throwable error) {
            errors.add(message);
        }
    };

    private Context context;
    private SharedPreferences prefs;
    private final TestKey key = new TestKey();

    @Before
    public void setUp() {
        context = ApplicationProvider.getApplicationContext();
        prefs = context.getSharedPreferences(KeystoreTokenStore.PREFS_NAME, Context.MODE_PRIVATE);
        prefs.edit().clear().commit();
    }

    private KeystoreTokenStore newStore() {
        return new KeystoreTokenStore(context, logger, key);
    }

    private static StoredSession session(String suffix) {
        return new StoredSession("access-" + suffix, "refresh-" + suffix, 1_000L);
    }

    @Test
    public void roundTripThroughAFreshInstance() {
        assertTrue(newStore().save(session("1")));

        assertEquals(session("1"), newStore().load());
        assertTrue(errors.isEmpty());
    }

    @Test
    public void anUncheckedFailureWhileSavingKeepsNoSessionAndReportsIt() {
        KeystoreTokenStore store = newStore();
        assertTrue(store.save(session("1")));
        key.failWith = new ProviderException("keystore broken");

        assertFalse(store.save(session("2")));

        // Neither the new session (memory) nor the old one (disk) is kept.
        assertNull(store.load());
        assertFalse(prefs.contains(KeystoreTokenStore.PREF_SESSION));
        assertEquals(1, key.deletions);
        assertEquals(1, errors.size());
    }

    @Test
    public void anUncheckedFailureWhileReadingMeansNoSession() {
        assertTrue(newStore().save(session("1")));
        key.failWith = new IllegalStateException("keystore broken");

        assertNull(newStore().load());

        assertFalse(prefs.contains(KeystoreTokenStore.PREF_SESSION));
        assertEquals(1, key.deletions);
        assertEquals(1, errors.size());
    }

    @Test
    public void aValueThatNoLongerDecryptsIsDeletedWithTheKey() {
        assertTrue(newStore().save(session("1")));
        // A new key, as after the Keystore invalidated the old one.
        key.delete();
        key.deletions = 0;

        assertNull(newStore().load());

        assertFalse(prefs.contains(KeystoreTokenStore.PREF_SESSION));
        assertEquals(1, key.deletions);
    }

    @Test
    public void afterAFailureANewSessionCanBeSaved() {
        KeystoreTokenStore store = newStore();
        key.failWith = new ProviderException("keystore broken");
        assertFalse(store.save(session("1")));

        key.failWith = null;
        assertTrue(store.save(session("2")));

        assertEquals(session("2"), newStore().load());
    }
}
