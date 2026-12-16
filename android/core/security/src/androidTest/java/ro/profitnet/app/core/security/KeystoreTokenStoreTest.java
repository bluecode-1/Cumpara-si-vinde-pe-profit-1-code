package ro.profitnet.app.core.security;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import android.content.Context;
import android.content.SharedPreferences;

import androidx.test.core.app.ApplicationProvider;
import androidx.test.ext.junit.runners.AndroidJUnit4;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

/** Needs a device: the Android Keystore is not available on the JVM. */
@RunWith(AndroidJUnit4.class)
public class KeystoreTokenStoreTest {

    private Context context;

    @Before
    public void setUp() {
        context = ApplicationProvider.getApplicationContext();
        new KeystoreTokenStore(context).clear();
    }

    @After
    public void tearDown() {
        new KeystoreTokenStore(context).clear();
    }

    private static StoredSession session(String suffix) {
        return new StoredSession("access-" + suffix, "refresh-" + suffix, 1_800_000_000_000L);
    }

    @Test
    public void sessionSurvivesANewInstance() {
        new KeystoreTokenStore(context).save(session("1"));

        StoredSession reopened = new KeystoreTokenStore(context).load();

        assertEquals(session("1"), reopened);
        assertEquals(1_800_000_000_000L, reopened.getExpiresAtMillis());
    }

    @Test
    public void sessionIsStoredAsOneValueAndNotInClearText() {
        new KeystoreTokenStore(context).save(session("1"));

        SharedPreferences prefs = context.getSharedPreferences(
                KeystoreTokenStore.PREFS_NAME, Context.MODE_PRIVATE);
        assertEquals(1, prefs.getAll().size());
        Object value = prefs.getAll().get(KeystoreTokenStore.PREF_SESSION);
        assertNotNull(value);
        assertFalse(value.toString().contains("access-1"));
        assertFalse(value.toString().contains("refresh-1"));
    }

    @Test
    public void saveReplacesThePreviousSession() {
        KeystoreTokenStore store = new KeystoreTokenStore(context);
        store.save(session("1"));
        store.save(session("2"));

        assertEquals(session("2"), store.load());
        assertEquals(session("2"), new KeystoreTokenStore(context).load());
    }

    @Test
    public void clearRemovesTheSession() {
        KeystoreTokenStore store = new KeystoreTokenStore(context);
        store.save(session("1"));

        store.clear();

        assertNull(store.load());
        assertNull(new KeystoreTokenStore(context).load());
    }

    @Test
    public void tamperedValueIsTreatedAsNoSession() {
        new KeystoreTokenStore(context).save(session("1"));
        SharedPreferences prefs = context.getSharedPreferences(
                KeystoreTokenStore.PREFS_NAME, Context.MODE_PRIVATE);
        String stored = prefs.getString(KeystoreTokenStore.PREF_SESSION, null);
        assertNotNull(stored);
        // Move the ciphertext under another name: the associated data no longer matches.
        prefs.edit().clear().putString(KeystoreTokenStore.PREF_LEGACY_ACCESS, stored)
                .putString(KeystoreTokenStore.PREF_LEGACY_REFRESH, stored).commit();

        assertNull(new KeystoreTokenStore(context).load());
        assertTrue(prefs.getAll().isEmpty());
    }

    @Test
    public void earlierTwoValueFormatIsMigrated() throws Exception {
        KeystoreTokenStore writer = new KeystoreTokenStore(context);
        SharedPreferences prefs = context.getSharedPreferences(
                KeystoreTokenStore.PREFS_NAME, Context.MODE_PRIVATE);
        prefs.edit()
                .putString(KeystoreTokenStore.PREF_LEGACY_ACCESS,
                        writer.encrypt(KeystoreTokenStore.PREF_LEGACY_ACCESS, "access-old"))
                .putString(KeystoreTokenStore.PREF_LEGACY_REFRESH,
                        writer.encrypt(KeystoreTokenStore.PREF_LEGACY_REFRESH, "refresh-old"))
                .commit();

        StoredSession migrated = new KeystoreTokenStore(context).load();

        assertEquals(new StoredSession("access-old", "refresh-old",
                StoredSession.EXPIRY_UNKNOWN), migrated);
        assertEquals(1, prefs.getAll().size());
        assertNotNull(prefs.getString(KeystoreTokenStore.PREF_SESSION, null));
    }

    @Test
    public void halfOfAnEarlierPairIsNotASession() throws Exception {
        KeystoreTokenStore writer = new KeystoreTokenStore(context);
        SharedPreferences prefs = context.getSharedPreferences(
                KeystoreTokenStore.PREFS_NAME, Context.MODE_PRIVATE);
        prefs.edit().putString(KeystoreTokenStore.PREF_LEGACY_ACCESS,
                writer.encrypt(KeystoreTokenStore.PREF_LEGACY_ACCESS, "access-old")).commit();

        assertNull(new KeystoreTokenStore(context).load());
        assertTrue(prefs.getAll().isEmpty());
    }
}
