package ro.profitnet.app.feature.onboarding.data;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.IOException;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.RecordedRequest;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;

import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.model.Category;
import ro.profitnet.app.core.model.Consent;
import ro.profitnet.app.core.model.ConsentPurpose;
import ro.profitnet.app.core.model.GeoPoint;
import ro.profitnet.app.core.model.User;
import ro.profitnet.app.core.network.api.CatalogApi;
import ro.profitnet.app.core.network.api.MeApi;

public class ProfileRepositoryImplTest {

    private final ApiTestServer api = new ApiTestServer();
    private final ProfileRepositoryImpl repository = new ProfileRepositoryImpl(
            api.create(MeApi.class), api.create(CatalogApi.class), api.apiCaller);

    public ProfileRepositoryImplTest() throws IOException {
    }

    @Before
    public void signIn() {
        api.sessionManager.saveTokens("access-1", "refresh-1", 900);
    }

    @After
    public void tearDown() throws IOException {
        api.shutdown();
    }

    private static JsonObject jsonObject(RecordedRequest request) {
        return JsonParser.parseString(request.getBody().readUtf8()).getAsJsonObject();
    }

    @Test
    public void saveConsentsPutsEveryDecisionWithTheToken() throws Exception {
        api.server.enqueue(new MockResponse().setResponseCode(204));

        Result<Void> result = repository.saveConsents(Arrays.asList(
                Consent.decision(ConsentPurpose.TERMS, true, "2026-11"),
                Consent.decision(ConsentPurpose.MARKETING, false, "2026-11")));

        assertTrue(result.isSuccess());
        RecordedRequest request = api.server.takeRequest();
        assertEquals("PUT", request.getMethod());
        assertEquals("/v1/me/consents", request.getPath());
        assertEquals("Bearer access-1", request.getHeader("Authorization"));
        JsonArray sent = JsonParser.parseString(request.getBody().readUtf8()).getAsJsonArray();
        assertEquals(2, sent.size());
        assertEquals("TERMS", sent.get(0).getAsJsonObject().get("purpose").getAsString());
        assertTrue(sent.get(0).getAsJsonObject().get("granted").getAsBoolean());
        assertFalse(sent.get(1).getAsJsonObject().get("granted").getAsBoolean());
        assertEquals("2026-11",
                sent.get(1).getAsJsonObject().get("policyVersion").getAsString());
    }

    @Test
    public void updateDisplayNameSendsOnlyTheName() throws Exception {
        api.enqueueFixture(200, "me.onboarded.200.json");

        Result<User> result = repository.updateDisplayName("Ioana");

        assertEquals("Ioana", result.getValue().getDisplayName());
        RecordedRequest request = api.server.takeRequest();
        assertEquals("PATCH", request.getMethod());
        assertEquals("/v1/me", request.getPath());
        JsonObject sent = jsonObject(request);
        assertEquals(1, sent.size());
        assertEquals("Ioana", sent.get("displayName").getAsString());
    }

    @Test
    public void updateHomeLocationSendsTheCoordinates() throws Exception {
        api.enqueueFixture(200, "me.onboarded.200.json");

        assertTrue(repository.updateHomeLocation(new GeoPoint(46.77, 23.6)).isSuccess());

        JsonObject location = jsonObject(api.server.takeRequest()).getAsJsonObject("homeLocation");
        assertEquals(46.77, location.get("lat").getAsDouble(), 0.0);
        assertEquals(23.6, location.get("lng").getAsDouble(), 0.0);
    }

    @Test
    public void completingWithoutInterestsSendsNoInterestList() throws Exception {
        api.enqueueFixture(200, "me.onboarded.200.json");

        Result<User> result = repository.completeOnboarding(Collections.emptyList());

        assertTrue(result.getValue().isOnboardingCompleted());
        JsonObject sent = jsonObject(api.server.takeRequest());
        assertTrue(sent.get("onboardingCompleted").getAsBoolean());
        assertNull(sent.get("interestCategoryIds"));
    }

    @Test
    public void completingWithInterestsSendsThem() throws Exception {
        api.enqueueFixture(200, "me.onboarded.200.json");

        repository.completeOnboarding(Arrays.asList("c1", "c2"));

        JsonArray ids = jsonObject(api.server.takeRequest()).getAsJsonArray("interestCategoryIds");
        assertEquals(2, ids.size());
        assertEquals("c1", ids.get(0).getAsString());
    }

    @Test
    public void categoriesArePublicAndMapped() throws Exception {
        api.enqueueFixture(200, "categories.200.json");

        List<Category> categories = repository.getCategories().getValue();

        assertFalse(categories.isEmpty());
        assertEquals("Haine și încălțăminte", categories.get(0).getName());
        RecordedRequest request = api.server.takeRequest();
        assertEquals("/v1/categories", request.getPath());
        assertNull(request.getHeader("Authorization"));
    }

    @Test
    public void aRateLimitCarriesTheWaitingTime() {
        api.server.enqueue(new MockResponse().setResponseCode(429)
                .setHeader("Retry-After", "42"));

        Result<User> result = repository.updateDisplayName("Ioana");

        assertTrue(result.getError().isRateLimited());
        assertEquals(42, result.getError().getRetryAfterSeconds());
    }

    @Test
    public void aBodyOfTheWrongShapeIsAnUnknownErrorNotACrash() {
        api.server.enqueue(new MockResponse().setResponseCode(200)
                .setHeader("Content-Type", "application/json")
                .setBody("[1, 2, 3]"));

        Result<User> result = repository.updateDisplayName("Ioana");

        assertTrue(result.isFailure());
    }
}
