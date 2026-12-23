package ro.profitnet.app.feature.onboarding.data;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.IOException;

import okhttp3.mockwebserver.RecordedRequest;

import org.junit.After;
import org.junit.Test;

import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.model.AuthSession;
import ro.profitnet.app.core.model.OtpChallenge;
import ro.profitnet.app.core.network.api.AuthApi;
import ro.profitnet.app.feature.onboarding.domain.OnboardingErrors;

public class AuthRepositoryImplTest {

    private final ApiTestServer api = new ApiTestServer();
    private final AuthRepositoryImpl repository = new AuthRepositoryImpl(
            api.create(AuthApi.class), api.apiCaller, api.sessionManager);

    public AuthRepositoryImplTest() throws IOException {
    }

    @After
    public void tearDown() throws IOException {
        api.shutdown();
    }

    private static JsonObject body(RecordedRequest request) {
        return JsonParser.parseString(request.getBody().readUtf8()).getAsJsonObject();
    }

    @Test
    public void requestOtpPostsThePhoneWithoutAToken() throws Exception {
        api.sessionManager.saveTokens("old-access", "old-refresh", 900);
        api.enqueueFixture(202, "auth_otp_request.202.json");

        Result<OtpChallenge> result = repository.requestOtp("+40712345678");

        assertEquals("0193f6a0-1c2d-7b3a-9e4f-5a6b7c8d9e01",
                result.getValue().getChallengeId());
        assertEquals(30, result.getValue().getRetryAfterSeconds());
        RecordedRequest request = api.server.takeRequest();
        assertEquals("POST", request.getMethod());
        assertEquals("/v1/auth/otp/request", request.getPath());
        assertNull(request.getHeader("Authorization"));
        assertEquals("+40712345678", body(request).get("phone").getAsString());
    }

    @Test
    public void verifyOtpStoresTheSession() throws Exception {
        api.enqueueFixture(200, "auth_otp_verify.200.json");

        Result<AuthSession> result = repository.verifyOtp("challenge-1", "123456");

        assertFalse(result.getValue().getUser().isOnboardingCompleted());
        assertEquals("fixture.access.token", api.sessionManager.getAccessToken());
        assertEquals("fixture-refresh-token-1", api.sessionManager.getRefreshToken());
        JsonObject sent = body(api.server.takeRequest());
        assertEquals("challenge-1", sent.get("challengeId").getAsString());
        assertEquals("123456", sent.get("code").getAsString());
    }

    @Test
    public void aWrongCodeIsReportedAndNoSessionIsStored() {
        api.server.enqueue(new okhttp3.mockwebserver.MockResponse().setResponseCode(422)
                .setHeader("Content-Type", "application/problem+json")
                .setBody(fixtureOrFail("problem_otp_invalid.422.json")));

        Result<AuthSession> result = repository.verifyOtp("challenge-1", "000000");

        assertTrue(result.getError().hasCode(AppError.CODE_OTP_INVALID));
        assertFalse(api.sessionManager.hasSession());
    }

    @Test
    public void aSessionThatCannotBeStoredFailsTheSignIn() throws Exception {
        api.tokenStore.failSaves = true;
        api.enqueueFixture(200, "auth_otp_verify.200.json");

        Result<AuthSession> result = repository.verifyOtp("challenge-1", "123456");

        assertTrue(result.getError().hasCode(OnboardingErrors.SESSION_NOT_SAVED));
        assertFalse(api.sessionManager.hasSession());
    }

    @Test
    public void noConnectionIsANetworkError() throws Exception {
        api.shutdown();

        Result<OtpChallenge> result = repository.requestOtp("+40712345678");

        assertTrue(result.getError().hasCode(AppError.CODE_NETWORK));
    }

    private static String fixtureOrFail(String name) {
        try {
            return ApiTestServer.fixture(name);
        } catch (IOException e) {
            throw new AssertionError(e);
        }
    }
}
