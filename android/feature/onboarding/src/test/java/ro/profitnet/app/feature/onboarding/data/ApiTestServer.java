package ro.profitnet.app.feature.onboarding.data;

import com.google.gson.Gson;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

import okhttp3.OkHttpClient;
import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.MockWebServer;
import retrofit2.Retrofit;
import retrofit2.converter.gson.GsonConverterFactory;
import ro.profitnet.app.core.network.ApiCaller;
import ro.profitnet.app.core.network.AuthInterceptor;
import ro.profitnet.app.core.network.ProblemJsonParser;
import ro.profitnet.app.core.security.SessionManager;
import ro.profitnet.app.core.security.StoredSession;
import ro.profitnet.app.core.security.TokenStore;

/**
 * The app's HTTP stack (Retrofit, Gson, the auth interceptor, {@link ApiCaller}) against a
 * {@link MockWebServer} that answers with the shared fixtures in {@code api/fixtures}.
 */
final class ApiTestServer {

    /** In-memory {@link TokenStore} that can be told to fail like a broken Keystore. */
    static final class TestTokenStore implements TokenStore {
        private StoredSession session;
        boolean failSaves;

        @Override
        public synchronized StoredSession load() {
            return session;
        }

        @Override
        public synchronized boolean save(StoredSession newSession) {
            session = failSaves ? null : newSession;
            return !failSaves;
        }

        @Override
        public synchronized void clear() {
            session = null;
        }
    }

    final MockWebServer server = new MockWebServer();
    final TestTokenStore tokenStore = new TestTokenStore();
    final SessionManager sessionManager = new SessionManager(tokenStore);
    final ApiCaller apiCaller;
    final Retrofit retrofit;

    ApiTestServer() throws IOException {
        server.start();
        Gson gson = new Gson();
        OkHttpClient client = new OkHttpClient.Builder()
                .addInterceptor(new AuthInterceptor(sessionManager))
                .build();
        retrofit = new Retrofit.Builder()
                .baseUrl(server.url("/v1/"))
                .client(client)
                .addConverterFactory(GsonConverterFactory.create(gson))
                .build();
        apiCaller = new ApiCaller(new ProblemJsonParser(gson));
    }

    <T> T create(Class<T> api) {
        return retrofit.create(api);
    }

    void enqueueFixture(int status, String fixture) throws IOException {
        server.enqueue(new MockResponse().setResponseCode(status)
                .setHeader("Content-Type", fixture.startsWith("problem_")
                        ? "application/problem+json" : "application/json")
                .setBody(fixture(fixture)));
    }

    void shutdown() throws IOException {
        server.shutdown();
    }

    static String fixture(String name) throws IOException {
        String dir = System.getProperty("profitnet.fixturesDir");
        if (dir == null) {
            throw new IllegalStateException("profitnet.fixturesDir is not set; run through Gradle");
        }
        return new String(Files.readAllBytes(Paths.get(dir, name)), StandardCharsets.UTF_8);
    }
}
