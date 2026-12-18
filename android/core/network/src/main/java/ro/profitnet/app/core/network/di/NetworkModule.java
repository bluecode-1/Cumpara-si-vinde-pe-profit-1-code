package ro.profitnet.app.core.network.di;

import android.content.Context;

import com.google.gson.Gson;

import java.io.File;
import java.util.Set;
import java.util.concurrent.TimeUnit;

import javax.inject.Singleton;

import dagger.Module;
import dagger.Provides;
import dagger.hilt.InstallIn;
import dagger.hilt.android.qualifiers.ApplicationContext;
import dagger.hilt.components.SingletonComponent;
import okhttp3.Cache;
import okhttp3.CertificatePinner;
import okhttp3.Interceptor;
import okhttp3.OkHttpClient;
import retrofit2.Retrofit;
import retrofit2.converter.gson.GsonConverterFactory;
import ro.profitnet.app.core.common.Clock;
import ro.profitnet.app.core.common.diagnostics.AppLogger;
import ro.profitnet.app.core.network.ApiCaller;
import ro.profitnet.app.core.network.AuthInterceptor;
import ro.profitnet.app.core.network.BuildConfig;
import ro.profitnet.app.core.network.CertificatePinnerFactory;
import ro.profitnet.app.core.network.IdempotencyKeyInterceptor;
import ro.profitnet.app.core.network.LanguageInterceptor;
import ro.profitnet.app.core.network.ProblemJsonParser;
import ro.profitnet.app.core.network.TokenAuthenticator;
import ro.profitnet.app.core.network.TokenRefresher;
import ro.profitnet.app.core.network.api.AuthApi;
import ro.profitnet.app.core.network.api.CatalogApi;
import ro.profitnet.app.core.network.api.MeApi;
import ro.profitnet.app.core.security.SessionManager;

@Module
@InstallIn(SingletonComponent.class)
public final class NetworkModule {

    private static final long CONNECT_TIMEOUT_SECONDS = 15;
    private static final long READ_WRITE_TIMEOUT_SECONDS = 30;
    private static final long HTTP_CACHE_BYTES = 10L * 1024 * 1024;
    private static final String HTTP_CACHE_DIR = "http";

    private NetworkModule() {
    }

    @Provides
    @Singleton
    static Gson provideGson() {
        return new Gson();
    }

    @Provides
    @Singleton
    static CertificatePinner provideCertificatePinner() {
        return CertificatePinnerFactory.create(
                BuildConfig.API_BASE_URL, BuildConfig.CERTIFICATE_PINS);
    }

    /**
     * Base client: timeouts, pinning, the {@code Accept-Language} and {@code Idempotency-Key}
     * headers and (debug only) the fake API.
     */
    @Provides
    @Singleton
    @RefreshClient
    static OkHttpClient provideRefreshOkHttpClient(CertificatePinner certificatePinner,
            @DemoInterceptors Set<Interceptor> demoInterceptors) {
        OkHttpClient.Builder builder = new OkHttpClient.Builder()
                .connectTimeout(CONNECT_TIMEOUT_SECONDS, TimeUnit.SECONDS)
                .readTimeout(READ_WRITE_TIMEOUT_SECONDS, TimeUnit.SECONDS)
                .writeTimeout(READ_WRITE_TIMEOUT_SECONDS, TimeUnit.SECONDS)
                .certificatePinner(certificatePinner)
                .addInterceptor(new LanguageInterceptor())
                .addInterceptor(new IdempotencyKeyInterceptor());
        for (Interceptor interceptor : demoInterceptors) {
            builder.addInterceptor(interceptor);
        }
        return builder.build();
    }

    @Provides
    @Singleton
    @RefreshClient
    static AuthApi provideRefreshAuthApi(@RefreshClient OkHttpClient client, Gson gson) {
        return buildRetrofit(client, gson).create(AuthApi.class);
    }

    @Provides
    @Singleton
    static ProblemJsonParser provideProblemJsonParser(Gson gson) {
        return new ProblemJsonParser(gson);
    }

    /** The one place tokens are refreshed, shared by the interceptor and the authenticator. */
    @Provides
    @Singleton
    static TokenRefresher provideTokenRefresher(SessionManager sessionManager,
            @RefreshClient AuthApi refreshApi, ProblemJsonParser problemJsonParser, Clock clock,
            AppLogger logger) {
        return new TokenRefresher(sessionManager, refreshApi, problemJsonParser, clock, logger);
    }

    /**
     * HTTP cache of the main client (10 MB in the app's private cache directory), so that
     * responses the server marks cacheable, such as {@code GET /categories} with its ETag, are
     * revalidated instead of downloaded again. What is stored, and for how long, is decided by
     * the server's {@code Cache-Control}, {@code ETag} and {@code Vary} headers; nothing is forced.
     * The contract marks no authenticated endpoint cacheable, and an entry without freshness
     * information is only reused after the server revalidated it for the current token.
     */
    @Provides
    @Singleton
    static Cache provideHttpCache(@ApplicationContext Context context) {
        return new Cache(new File(context.getCacheDir(), HTTP_CACHE_DIR), HTTP_CACHE_BYTES);
    }

    /**
     * Main client: shares the pool of the base client and adds authentication and the HTTP
     * cache. The refresh client keeps no cache: a refresh is a POST and is never stored.
     */
    @Provides
    @Singleton
    static OkHttpClient provideOkHttpClient(@RefreshClient OkHttpClient baseClient, Cache cache,
            SessionManager sessionManager, TokenRefresher tokenRefresher, AppLogger logger) {
        OkHttpClient.Builder builder = baseClient.newBuilder().cache(cache);
        // The auth interceptor must run before the fake API so that the fake sees the token.
        builder.interceptors().add(0, new AuthInterceptor(sessionManager, tokenRefresher));
        return builder
                .authenticator(new TokenAuthenticator(sessionManager, tokenRefresher, logger))
                .build();
    }

    @Provides
    @Singleton
    static Retrofit provideRetrofit(OkHttpClient client, Gson gson) {
        return buildRetrofit(client, gson);
    }

    @Provides
    @Singleton
    static AuthApi provideAuthApi(Retrofit retrofit) {
        return retrofit.create(AuthApi.class);
    }

    @Provides
    @Singleton
    static MeApi provideMeApi(Retrofit retrofit) {
        return retrofit.create(MeApi.class);
    }

    @Provides
    @Singleton
    static CatalogApi provideCatalogApi(Retrofit retrofit) {
        return retrofit.create(CatalogApi.class);
    }

    @Provides
    @Singleton
    static ApiCaller provideApiCaller(ProblemJsonParser problemJsonParser, AppLogger logger) {
        return new ApiCaller(problemJsonParser, logger);
    }

    private static Retrofit buildRetrofit(OkHttpClient client, Gson gson) {
        return new Retrofit.Builder()
                .baseUrl(BuildConfig.API_BASE_URL)
                .client(client)
                .addConverterFactory(GsonConverterFactory.create(gson))
                .build();
    }
}
