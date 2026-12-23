package ro.profitnet.app.di;

import dagger.Binds;
import dagger.Module;
import dagger.hilt.InstallIn;
import dagger.hilt.components.SingletonComponent;
import ro.profitnet.app.MeServerProfileSource;
import ro.profitnet.app.ServerProfileSource;

@Module
@InstallIn(SingletonComponent.class)
public abstract class AppModule {

    @Binds
    abstract ServerProfileSource bindServerProfileSource(MeServerProfileSource impl);
}
