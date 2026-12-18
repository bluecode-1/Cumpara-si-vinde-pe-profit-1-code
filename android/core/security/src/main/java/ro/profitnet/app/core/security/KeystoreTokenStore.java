package ro.profitnet.app.core.security;

import android.annotation.SuppressLint;
import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;

import androidx.annotation.Nullable;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyStore;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

import org.json.JSONException;
import org.json.JSONObject;

import ro.profitnet.app.core.common.diagnostics.AppLogger;

/**
 * {@link TokenStore} that encrypts the session with an AES-256/GCM key held in the Android
 * Keystore (the key material never leaves the Keystore) and keeps only the ciphertext in a
 * private SharedPreferences file. The preference key is bound into the ciphertext as
 * associated data, so a stored value cannot be swapped between entries.
 *
 * <p>The access token, the refresh token and the expiry are serialized together and stored as
 * <em>one</em> encrypted value, so the pair is always replaced atomically. Installations that
 * still hold the earlier format (two separately encrypted tokens) are migrated on first read;
 * their expiry is unknown until the next refresh.
 *
 * <p>The deprecated androidx.security:security-crypto library is deliberately not used.
 *
 * <p>If a value cannot be decrypted (key invalidated, restored data from another device, or a
 * Keystore that fails with an unchecked {@code ProviderException} on some devices) the session
 * is treated as absent: the stored value and the key are deleted, which sends the user back to
 * sign-in. If a session cannot be encrypted or written, nothing is kept, not even in memory, and
 * {@link #save} reports the failure to the caller.
 *
 * <p>Writes use {@code commit()} on purpose: a rotated refresh token must be on disk before the
 * caller continues, otherwise a crash could leave the device with a token the server has
 * already revoked. Callers are on background threads.
 */
@SuppressLint("ApplySharedPref")
public final class KeystoreTokenStore implements TokenStore {

    static final String PREFS_NAME = "profitnet_session";
    static final String KEY_ALIAS = "profitnet_session_key";
    /** The whole session as one encrypted value. */
    static final String PREF_SESSION = "session";
    /** Earlier format: one encrypted value per token. Read once, then removed. */
    static final String PREF_LEGACY_ACCESS = "access_token";
    static final String PREF_LEGACY_REFRESH = "refresh_token";

    private static final String TAG = "KeystoreTokenStore";
    private static final String ANDROID_KEYSTORE = "AndroidKeyStore";
    private static final String TRANSFORMATION = "AES/GCM/NoPadding";
    private static final int KEY_SIZE_BITS = 256;
    private static final int GCM_TAG_BITS = 128;

    private static final String JSON_ACCESS = "accessToken";
    private static final String JSON_REFRESH = "refreshToken";
    private static final String JSON_EXPIRES_AT = "expiresAtMillis";

    /** The Keystore key; replaced in tests. */
    interface SessionKey {
        SecretKey getOrCreate() throws GeneralSecurityException;

        void delete() throws GeneralSecurityException;
    }

    private final SharedPreferences prefs;
    private final AppLogger logger;
    private final SessionKey key;
    private final Object lock = new Object();

    // Decrypted copy kept in memory so that the interceptor does not hit the Keystore on
    // every request. Guarded by "lock".
    private boolean loaded;
    @Nullable
    private StoredSession session;

    public KeystoreTokenStore(Context context) {
        this(context, AppLogger.NONE);
    }

    public KeystoreTokenStore(Context context, AppLogger logger) {
        this(context, logger, new AndroidKeystoreKey());
    }

    KeystoreTokenStore(Context context, AppLogger logger, SessionKey key) {
        this.prefs = context.getApplicationContext()
                .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
        this.logger = logger;
        this.key = key;
    }

    @Nullable
    @Override
    public StoredSession load() {
        synchronized (lock) {
            ensureLoaded();
            return session;
        }
    }

    @Override
    public boolean save(StoredSession newSession) {
        if (newSession == null) {
            throw new IllegalArgumentException("Session must not be null");
        }
        synchronized (lock) {
            String encrypted;
            try {
                encrypted = encrypt(PREF_SESSION, serialize(newSession));
            } catch (GeneralSecurityException | JSONException | RuntimeException e) {
                // The Keystore is unusable. The tokens are never written unencrypted, and not
                // kept in memory either: the caller is told and the user signs in again.
                logger.error(TAG, "The session could not be encrypted; nothing was kept", e);
                wipe(true);
                return false;
            }
            // One value, one commit(): the pair is replaced atomically and is on disk before
            // the caller carries on.
            boolean written = prefs.edit()
                    .putString(PREF_SESSION, encrypted)
                    .remove(PREF_LEGACY_ACCESS)
                    .remove(PREF_LEGACY_REFRESH)
                    .commit();
            if (!written) {
                logger.error(TAG, "The session could not be written to disk; nothing was kept",
                        null);
                wipe(false);
                return false;
            }
            session = newSession;
            loaded = true;
            return true;
        }
    }

    @Override
    public void clear() {
        synchronized (lock) {
            prefs.edit().clear().commit();
            session = null;
            loaded = true;
        }
    }

    private void ensureLoaded() {
        if (loaded) {
            return;
        }
        try {
            String encrypted = prefs.getString(PREF_SESSION, null);
            if (encrypted != null) {
                session = deserialize(decrypt(PREF_SESSION, encrypted));
            } else {
                session = migrateLegacy();
            }
        } catch (GeneralSecurityException | JSONException | RuntimeException e) {
            // RuntimeException: a malformed value (IllegalArgumentException) or a failing
            // Keystore (ProviderException, IllegalStateException).
            logger.error(TAG, "The stored session could not be read; signing out", e);
            wipe(true);
        }
        loaded = true;
    }

    /**
     * Forgets the session: the stored values and, if the key itself may be at fault, the key
     * (a new one is generated for the next sign-in). Must be called with {@link #lock} held.
     */
    private void wipe(boolean deleteKey) {
        session = null;
        loaded = true;
        prefs.edit().clear().commit();
        if (deleteKey) {
            try {
                key.delete();
            } catch (GeneralSecurityException | RuntimeException e) {
                logger.error(TAG, "The session key could not be deleted", e);
            }
        }
    }

    /** Reads the two-value format of earlier versions and rewrites it as one value. */
    @Nullable
    private StoredSession migrateLegacy() throws GeneralSecurityException, JSONException {
        String encryptedAccess = prefs.getString(PREF_LEGACY_ACCESS, null);
        String encryptedRefresh = prefs.getString(PREF_LEGACY_REFRESH, null);
        if (encryptedAccess == null && encryptedRefresh == null) {
            return null;
        }
        if (encryptedAccess == null || encryptedRefresh == null) {
            // Half a pair is not a session.
            prefs.edit().clear().commit();
            return null;
        }
        StoredSession migrated = new StoredSession(
                decrypt(PREF_LEGACY_ACCESS, encryptedAccess),
                decrypt(PREF_LEGACY_REFRESH, encryptedRefresh),
                StoredSession.EXPIRY_UNKNOWN);
        prefs.edit()
                .putString(PREF_SESSION, encrypt(PREF_SESSION, serialize(migrated)))
                .remove(PREF_LEGACY_ACCESS)
                .remove(PREF_LEGACY_REFRESH)
                .commit();
        logger.info(TAG, "Migrated the stored session to the single-value format");
        return migrated;
    }

    private static String serialize(StoredSession value) throws JSONException {
        return new JSONObject()
                .put(JSON_ACCESS, value.getAccessToken())
                .put(JSON_REFRESH, value.getRefreshToken())
                .put(JSON_EXPIRES_AT, value.getExpiresAtMillis())
                .toString();
    }

    private static StoredSession deserialize(String json) throws JSONException {
        JSONObject object = new JSONObject(json);
        return new StoredSession(
                object.getString(JSON_ACCESS),
                object.getString(JSON_REFRESH),
                object.optLong(JSON_EXPIRES_AT, StoredSession.EXPIRY_UNKNOWN));
    }

    /** Package-private so that the device test can write the earlier format. */
    String encrypt(String name, String plainText) throws GeneralSecurityException {
        Cipher cipher = Cipher.getInstance(TRANSFORMATION);
        // The Keystore generates a fresh random IV for every encryption.
        cipher.init(Cipher.ENCRYPT_MODE, key.getOrCreate());
        cipher.updateAAD(name.getBytes(StandardCharsets.UTF_8));
        byte[] iv = cipher.getIV();
        byte[] cipherText = cipher.doFinal(plainText.getBytes(StandardCharsets.UTF_8));
        ByteBuffer buffer = ByteBuffer.allocate(1 + iv.length + cipherText.length);
        buffer.put((byte) iv.length);
        buffer.put(iv);
        buffer.put(cipherText);
        return Base64.encodeToString(buffer.array(), Base64.NO_WRAP);
    }

    private String decrypt(String name, String encoded) throws GeneralSecurityException {
        byte[] data = Base64.decode(encoded, Base64.NO_WRAP);
        if (data.length < 2) {
            throw new GeneralSecurityException("Stored value is too short");
        }
        int ivLength = data[0];
        if (ivLength <= 0 || data.length <= 1 + ivLength) {
            throw new GeneralSecurityException("Stored value is malformed");
        }
        Cipher cipher = Cipher.getInstance(TRANSFORMATION);
        cipher.init(Cipher.DECRYPT_MODE, key.getOrCreate(),
                new GCMParameterSpec(GCM_TAG_BITS, data, 1, ivLength));
        cipher.updateAAD(name.getBytes(StandardCharsets.UTF_8));
        byte[] plain = cipher.doFinal(data, 1 + ivLength, data.length - 1 - ivLength);
        return new String(plain, StandardCharsets.UTF_8);
    }

    /** AES-256/GCM key in the Android Keystore; the key material never leaves it. */
    static final class AndroidKeystoreKey implements SessionKey {

        @Override
        public SecretKey getOrCreate() throws GeneralSecurityException {
            java.security.Key existing = keyStore().getKey(KEY_ALIAS, null);
            if (existing instanceof SecretKey) {
                return (SecretKey) existing;
            }
            KeyGenerator generator =
                    KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE);
            generator.init(new KeyGenParameterSpec.Builder(KEY_ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(KEY_SIZE_BITS)
                    .build());
            return generator.generateKey();
        }

        @Override
        public void delete() throws GeneralSecurityException {
            KeyStore keyStore = keyStore();
            if (keyStore.containsAlias(KEY_ALIAS)) {
                keyStore.deleteEntry(KEY_ALIAS);
            }
        }

        private static KeyStore keyStore() throws GeneralSecurityException {
            try {
                KeyStore keyStore = KeyStore.getInstance(ANDROID_KEYSTORE);
                keyStore.load(null);
                return keyStore;
            } catch (java.io.IOException e) {
                throw new GeneralSecurityException(e);
            }
        }
    }
}
