package ro.profitnet.app;

import java.util.concurrent.TimeUnit;

import javax.inject.Inject;

import retrofit2.Call;
import ro.profitnet.app.core.common.AppError;
import ro.profitnet.app.core.common.Result;
import ro.profitnet.app.core.model.User;
import ro.profitnet.app.core.network.ApiCaller;
import ro.profitnet.app.core.network.api.MeApi;
import ro.profitnet.app.core.network.dto.MeDto;
import ro.profitnet.app.core.network.mapper.ModelMappers;

/** {@link ServerProfileSource} on {@code GET /me}, with the start-up time limit. */
public final class MeServerProfileSource implements ServerProfileSource {

    private final MeApi meApi;
    private final ApiCaller apiCaller;

    @Inject
    public MeServerProfileSource(MeApi meApi, ApiCaller apiCaller) {
        this.meApi = meApi;
        this.apiCaller = apiCaller;
    }

    @Override
    public Result<User> fetchProfile() {
        Call<MeDto> call = meApi.getMe();
        // The whole call, including a token refresh after a 401.
        call.timeout().timeout(StartDestinationResolver.RECONCILE_TIMEOUT_MILLIS,
                TimeUnit.MILLISECONDS);
        Result<MeDto> result = apiCaller.execute(call);
        if (result.isFailure()) {
            return Result.failure(result.getError());
        }
        User user = ModelMappers.toUser(result.getValue());
        return user == null
                ? Result.failure(AppError.unknown(AppError.NO_HTTP_STATUS))
                : Result.success(user);
    }
}
