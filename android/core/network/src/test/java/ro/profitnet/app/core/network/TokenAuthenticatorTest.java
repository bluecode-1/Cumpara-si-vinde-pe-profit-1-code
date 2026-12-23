package ro.profitnet.app.core.network;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import androidx.annotation.NonNull;

import com.google.gson.Gson;

import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

import okhttp3.OkHttpClient;
import okhttp3.mockwebserver.Dispatcher;
import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.MockWebServer;
import okhttp3.mockwebserver.RecordedRequest;
import okhttp3.mockwebserver.SocketPolicy;
import retrofit2.Response;
import retrofit2.Retrofit;
import retrofit2.converter.gson.GsonConverterFactory;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;

import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.network.api.AuthApi;
import ro.profitnet.app.core.network.api.CatalogApi;
import ro.profitnet.app.core.network.api.MeApi;
import ro.profitnet.app.core.network.dto.MeDto;
import ro.profitnet.app.core.network.dto.MeUpdateDto;
import ro.profitnet.app.core.security.SessionManager;

public class TokenAuthenticatorTest {

    private static final String OLD_ACCESS = "old-access";
    private static final String OLD_REFRESH = "old-refresh";
    // Values of api/fixtures/auth_refresh.200.json
    private static final String NEW_ACCESS = "fixture.access.token.2";
    private static final String NEW_REFRESH = "fixture-refresh-token-2";
    private static final long NOW = 1_700_000_000_000L;
    private static final long LIFETIME_SECONDS = 900;

    private MockWebServer server;
    private SessionManager sessionManager;
    private AtomicInteger expiredCalls;
    private final AtomicLong now = new AtomicLong(NOW);
    private MeApi meApi;
    private CatalogApi catalogApi;
    private ApiCaller apiCaller;

    @Before
    public void setUp() throws IOException {
        server = new MockWebServer();
        server.start();

        sessionManager = new SessionManager(new InMemoryTokenStore(), now::get);
        sessionManager.saveTokens(OLD_ACCESS, OLD_REFRESH, LIFETIME_SECONDS);
        expiredCalls = new AtomicInteger();
        sessionManager.addSessionExpiredListener(expiredCalls::incrementAndGet);

        Gson gson = new Gson();
        ProblemJsonParser parser = new ProblemJsonParser(gson);
        // Same wiring as NetworkModule: the refresh API has no authenticator and no auth
        // interceptor.
        OkHttpClient baseClient = new OkHttpClient.Builder()
                .readTimeout(5, TimeUnit.SECONDS)
                .addInterceptor(new IdempotencyKeyInterceptor())
                .build();
        AuthApi refreshApi = retrofit(baseClient, gson).create(AuthApi.class);
        TokenRefresher refresher =
                new TokenRefresher(sessionManager, refreshApi, parser, now::get, AppLogger.NONE);
        OkHttpClient.Builder builder = baseClient.newBuilder();
        builder.interceptors().add(0, new AuthInterceptor(sessionManager, refresher));
        OkHttpClient client = builder
                .authenticator(new TokenAuthenticator(sessionManager, refresher, AppLogger.NONE))
                .build();
        Retrofit retrofit = retrofit(client, gson);
        meApi = retrofit.create(MeApi.class);
        catalogApi = retrofit.create(CatalogApi.class);
        apiCaller = new ApiCaller(parser);
    }

    @After
    public void tearDown() throws IOException {
        server.shutdown();
    }

    private Retrofit retrofit(OkHttpClient client, Gson gson) {
        return new Retrofit.Builder()
                .baseUrl(server.url("/v1/"))
                .client(client)
                .addConverterFactory(GsonConverterFactory.create(gson))
                .build();
    }

    private static MockResponse json(int code, String body) {
        return new MockResponse().setResponseCode(code)
                .setHeader("Content-Type", "application/json")
                .setBody(body);
    }

    private static MockResponse problem(int status, String code) {
        return new MockResponse().setResponseCode(status)
                .setHeader("Content-Type", "application/problem+json")
                .setBody("{\"type\":\"about:blank\",\"title\":\"x\",\"status\":" + status
                        + ",\"code\":\"" + code + "\"}");
    }

    private static MockResponse unauthorized() {
        return problem(401, "UNAUTHORIZED");
    }

    @Test
    public void attachesAccessTokenToAuthenticatedRequests() throws Exception {
        server.enqueue(json(200, Fixtures.read("me.new.200.json")));

        Response<MeDto> response = meApi.getMe().execute();

        assertTrue(response.isSuccessful());
        RecordedRequest request = server.takeRequest();
        assertEquals("/v1/me", request.getPath());
        assertEquals("Bearer " + OLD_ACCESS, request.getHeader("Authorization"));
    }

    @Test
    public void publicEndpointsGetNoTokenAndNoMarkerHeader() throws Exception {
        server.enqueue(json(200, Fixtures.read("categories.200.json")));

        assertTrue(catalogApi.listCategories().execute().isSuccessful());

        RecordedRequest request = server.takeRequest();
        assertNull(request.getHeader("Authorization"));
        assertNull(request.getHeader(AuthInterceptor.NO_AUTH_HEADER));
    }

    @Test
    public void on401RefreshesOnceAndRetriesWithNewToken() throws Exception {
        server.enqueue(unauthorized());
        server.enqueue(json(200, Fixtures.read("auth_refresh.200.json")));
        server.enqueue(json(200, Fixtures.read("me.onboarded.200.json")));

        Response<MeDto> response = meApi.getMe().execute();

        assertTrue(response.isSuccessful());
        assertEquals("Ioana", response.body().displayName);
        assertEquals(3, server.getRequestCount());

        RecordedRequest first = server.takeRequest();
        assertEquals("/v1/me", first.getPath());
        assertEquals("Bearer " + OLD_ACCESS, first.getHeader("Authorization"));

        RecordedRequest refresh = server.takeRequest();
        assertEquals("POST", refresh.getMethod());
        assertEquals("/v1/auth/refresh", refresh.getPath());
        assertNull(refresh.getHeader("Authorization"));
        assertEquals("{\"refreshToken\":\"" + OLD_REFRESH + "\"}", refresh.getBody().readUtf8());

        RecordedRequest retry = server.takeRequest();
        assertEquals("/v1/me", retry.getPath());
        assertEquals("Bearer " + NEW_ACCESS, retry.getHeader("Authorization"));

        assertEquals(NEW_ACCESS, sessionManager.getAccessToken());
        assertEquals(NEW_REFRESH, sessionManager.getRefreshToken());
        // expiresInSeconds of the fixture is kept as a moment in time.
        assertFalse(sessionManager.snapshot().expiresWithin(60_000L, NOW + 839_000L));
        assertTrue(sessionManager.snapshot().expiresWithin(60_000L, NOW + 841_000L));
        assertEquals(0, expiredCalls.get());
    }

    @Test
    public void second401AfterASuccessfulRefreshClearsTheSession() throws Exception {
        server.enqueue(unauthorized());
        server.enqueue(json(200, Fixtures.read("auth_refresh.200.json")));
        server.enqueue(unauthorized());

        Result<MeDto> result = apiCaller.execute(meApi.getMe());

        assertTrue(result.isFailure());
        assertEquals(new AppError(AppError.CODE_UNAUTHORIZED, 401), result.getError());
        // original + refresh + one retry, and no second refresh
        assertEquals(3, server.getRequestCount());
        assertFalse(sessionManager.hasSession());
        assertEquals(1, expiredCalls.get());
    }

    @Test
    public void refreshRejectedWith400Or401Or403ClearsSessionAndNotifies() throws Exception {
        int[] statuses = {400, 401, 403};
        for (int i = 0; i < statuses.length; i++) {
            sessionManager.saveTokens(OLD_ACCESS, OLD_REFRESH, LIFETIME_SECONDS);
            server.enqueue(unauthorized());
            server.enqueue(problem(statuses[i], "REFRESH_TOKEN_INVALID"));

            Result<MeDto> result = apiCaller.execute(meApi.getMe());

            assertTrue(result.isFailure());
            assertEquals(401, result.getError().getHttpStatus());
            assertFalse("status " + statuses[i], sessionManager.hasSession());
            assertNull(sessionManager.getRefreshToken());
            assertEquals(i + 1, expiredCalls.get());
        }
        assertEquals(6, server.getRequestCount());
    }

    @Test
    public void refreshAnswered503KeepsTheSession() throws Exception {
        server.enqueue(unauthorized());
        server.enqueue(new MockResponse().setResponseCode(503).setBody("<html>down</html>"));

        Result<MeDto> result = apiCaller.execute(meApi.getMe());

        assertTrue(result.isFailure());
        assertEquals(503, result.getError().getHttpStatus());
        assertTrue(sessionManager.hasSession());
        assertEquals(OLD_ACCESS, sessionManager.getAccessToken());
        assertEquals(OLD_REFRESH, sessionManager.getRefreshToken());
        assertEquals(0, expiredCalls.get());
        assertEquals(2, server.getRequestCount());
    }

    @Test
    public void refreshAnswered429KeepsTheSessionAndCarriesTheWaitingTime() throws Exception {
        server.enqueue(unauthorized());
        server.enqueue(problem(429, "RATE_LIMITED").setHeader("Retry-After", "17"));

        Result<MeDto> result = apiCaller.execute(meApi.getMe());

        assertTrue(result.getError().isRateLimited());
        assertEquals(17, result.getError().getRetryAfterSeconds());
        assertTrue(sessionManager.hasSession());
        assertEquals(OLD_REFRESH, sessionManager.getRefreshToken());
        assertEquals(0, expiredCalls.get());
    }

    @Test
    public void refreshSuccessWithoutUsableTokensKeepsTheSession() throws Exception {
        server.enqueue(unauthorized());
        server.enqueue(json(200, "{\"accessToken\":\"only-access\"}"));

        Result<MeDto> result = apiCaller.execute(meApi.getMe());

        assertTrue(result.isFailure());
        assertTrue(sessionManager.hasSession());
        assertEquals(OLD_ACCESS, sessionManager.getAccessToken());
        assertEquals(0, expiredCalls.get());
    }

    @Test
    public void unreadableRefreshResponseKeepsTheSession() throws Exception {
        server.enqueue(unauthorized());
        server.enqueue(json(200, "{not json"));

        Result<MeDto> result = apiCaller.execute(meApi.getMe());

        assertTrue(result.isFailure());
        assertTrue(sessionManager.hasSession());
        assertEquals(0, expiredCalls.get());
    }

    @Test
    public void connectivityFailureDuringRefreshKeepsSession() throws Exception {
        server.enqueue(unauthorized());
        server.enqueue(new MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST));

        Result<MeDto> result = apiCaller.execute(meApi.getMe());

        assertTrue(result.isFailure());
        assertEquals(AppError.CODE_NETWORK, result.getError().getCode());
        assertTrue(sessionManager.hasSession());
        assertEquals(OLD_REFRESH, sessionManager.getRefreshToken());
        assertEquals(0, expiredCalls.get());
    }

    @Test
    public void tokenAboutToExpireIsRefreshedBeforeTheRequest() throws Exception {
        // 59 s left: less than the 60 s margin.
        now.set(NOW + (LIFETIME_SECONDS - 59) * 1000L);
        server.enqueue(json(200, Fixtures.read("auth_refresh.200.json")));
        server.enqueue(json(200, Fixtures.read("me.onboarded.200.json")));

        Result<MeDto> result = apiCaller.execute(meApi.getMe());

        assertTrue(result.isSuccess());
        assertEquals("/v1/auth/refresh", server.takeRequest().getPath());
        RecordedRequest request = server.takeRequest();
        assertEquals("/v1/me", request.getPath());
        assertEquals("Bearer " + NEW_ACCESS, request.getHeader("Authorization"));
        assertEquals(NEW_ACCESS, sessionManager.getAccessToken());
    }

    @Test
    public void tokenWithMoreThanAMinuteLeftIsNotRefreshedEarly() throws Exception {
        now.set(NOW + (LIFETIME_SECONDS - 61) * 1000L);
        server.enqueue(json(200, Fixtures.read("me.onboarded.200.json")));

        assertTrue(apiCaller.execute(meApi.getMe()).isSuccess());

        assertEquals(1, server.getRequestCount());
        assertEquals("Bearer " + OLD_ACCESS, server.takeRequest().getHeader("Authorization"));
    }

    @Test
    public void transientFailureOfTheEarlyRefreshSendsTheRequestWithTheCurrentToken()
            throws Exception {
        now.set(NOW + (LIFETIME_SECONDS - 10) * 1000L);
        server.enqueue(new MockResponse().setResponseCode(503));
        server.enqueue(json(200, Fixtures.read("me.onboarded.200.json")));

        assertTrue(apiCaller.execute(meApi.getMe()).isSuccess());

        assertEquals("/v1/auth/refresh", server.takeRequest().getPath());
        assertEquals("Bearer " + OLD_ACCESS, server.takeRequest().getHeader("Authorization"));
        assertTrue(sessionManager.hasSession());
    }

    @Test
    public void signOutDuringAnInFlightRefreshIsNotUndone() throws Exception {
        final String refreshBody = Fixtures.read("auth_refresh.200.json");
        final CountDownLatch refreshReceived = new CountDownLatch(1);
        final CountDownLatch signedOut = new CountDownLatch(1);
        server.setDispatcher(new Dispatcher() {
            @NonNull
            @Override
            public MockResponse dispatch(@NonNull RecordedRequest request)
                    throws InterruptedException {
                if ("/v1/auth/refresh".equals(request.getPath())) {
                    refreshReceived.countDown();
                    // The user signs out while the refresh is on its way back.
                    signedOut.await(5, TimeUnit.SECONDS);
                    return json(200, refreshBody);
                }
                return unauthorized();
            }
        });

        Thread call = new Thread(() -> apiCaller.execute(meApi.getMe()));
        call.start();
        assertTrue(refreshReceived.await(5, TimeUnit.SECONDS));
        sessionManager.clear();
        signedOut.countDown();
        call.join(10_000);

        assertFalse(sessionManager.hasSession());
        assertNull(sessionManager.getAccessToken());
        assertNull(sessionManager.getRefreshToken());
    }

    @Test
    public void mutatingRequestsCarryAnIdempotencyKeyThatSurvivesThe401Retry()
            throws Exception {
        server.enqueue(unauthorized());
        server.enqueue(json(200, Fixtures.read("auth_refresh.200.json")));
        server.enqueue(json(200, Fixtures.read("me.onboarded.200.json")));

        MeUpdateDto update = new MeUpdateDto();
        update.displayName = "Ioana";
        assertTrue(apiCaller.execute(meApi.updateMe(update)).isSuccess());

        RecordedRequest first = server.takeRequest();
        RecordedRequest refresh = server.takeRequest();
        RecordedRequest retry = server.takeRequest();
        String key = first.getHeader(IdempotencyKeyInterceptor.HEADER);
        assertNotNull(key);
        assertEquals("PATCH", retry.getMethod());
        assertEquals(key, retry.getHeader(IdempotencyKeyInterceptor.HEADER));
        // The refresh is a call of its own.
        assertNotNull(refresh.getHeader(IdempotencyKeyInterceptor.HEADER));
        assertNotEquals(key, refresh.getHeader(IdempotencyKeyInterceptor.HEADER));
    }

    @Test
    public void everyLogicalCallGetsItsOwnKeyAndReadsGetNone() throws Exception {
        server.enqueue(json(200, Fixtures.read("me.onboarded.200.json")));
        server.enqueue(json(200, Fixtures.read("me.onboarded.200.json")));
        server.enqueue(json(200, Fixtures.read("me.onboarded.200.json")));

        assertTrue(apiCaller.execute(meApi.updateMe(new MeUpdateDto())).isSuccess());
        assertTrue(apiCaller.execute(meApi.updateMe(new MeUpdateDto())).isSuccess());
        assertTrue(apiCaller.execute(meApi.getMe()).isSuccess());

        String firstKey = server.takeRequest().getHeader(IdempotencyKeyInterceptor.HEADER);
        String secondKey = server.takeRequest().getHeader(IdempotencyKeyInterceptor.HEADER);
        assertNotNull(firstKey);
        assertNotNull(secondKey);
        assertNotEquals(firstKey, secondKey);
        assertNull(server.takeRequest().getHeader(IdempotencyKeyInterceptor.HEADER));
    }

    @Test
    public void concurrent401sShareASingleRefresh() throws Exception {
        final int parallelCalls = 4;
        final String refreshBody = Fixtures.read("auth_refresh.200.json");
        final String meBody = Fixtures.read("me.onboarded.200.json");
        final AtomicInteger refreshCalls = new AtomicInteger();
        final CountDownLatch allRejected = new CountDownLatch(parallelCalls);
        server.setDispatcher(new Dispatcher() {
            @NonNull
            @Override
            public MockResponse dispatch(@NonNull RecordedRequest request)
                    throws InterruptedException {
                if ("/v1/auth/refresh".equals(request.getPath())) {
                    refreshCalls.incrementAndGet();
                    // Hold the refresh until every call has been rejected, so that they all
                    // queue up behind the single in-flight refresh.
                    allRejected.await(5, TimeUnit.SECONDS);
                    return json(200, refreshBody);
                }
                if (("Bearer " + NEW_ACCESS).equals(request.getHeader("Authorization"))) {
                    return json(200, meBody);
                }
                allRejected.countDown();
                return unauthorized();
            }
        });

        List<Boolean> outcomes = Collections.synchronizedList(new ArrayList<>());
        List<Thread> threads = new ArrayList<>();
        for (int i = 0; i < parallelCalls; i++) {
            Thread thread = new Thread(() -> {
                try {
                    outcomes.add(meApi.getMe().execute().isSuccessful());
                } catch (IOException e) {
                    outcomes.add(false);
                }
            });
            threads.add(thread);
            thread.start();
        }
        for (Thread thread : threads) {
            thread.join(10_000);
        }

        assertEquals(parallelCalls, outcomes.size());
        assertFalse(outcomes.contains(false));
        assertEquals(1, refreshCalls.get());
        assertEquals(NEW_ACCESS, sessionManager.getAccessToken());
        assertEquals(0, expiredCalls.get());
    }

    @Test
    public void public401IsNotRefreshed() throws Exception {
        server.enqueue(unauthorized());

        Response<?> response = catalogApi.listCategories().execute();

        assertEquals(401, response.code());
        assertEquals(1, server.getRequestCount());
        assertTrue(sessionManager.hasSession());
    }
}
