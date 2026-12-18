package ro.profitnet.app.core.common;

import java.util.Objects;
import java.util.concurrent.Executor;

/** Executors injected wherever work must leave the main thread; replaced in tests. */
public final class AppExecutors {

    private final Executor io;
    private final Executor main;
    private final Executor location;

    /** The io executor also runs location requests. */
    public AppExecutors(Executor io, Executor main) {
        this(io, main, io);
    }

    public AppExecutors(Executor io, Executor main, Executor location) {
        this.io = Objects.requireNonNull(io, "io");
        this.main = Objects.requireNonNull(main, "main");
        this.location = Objects.requireNonNull(location, "location");
    }

    /** Network, disk and database work. */
    public Executor io() {
        return io;
    }

    /** The UI thread. */
    public Executor main() {
        return main;
    }

    /**
     * Waiting for a device location fix, which can take several seconds; kept apart so that it
     * never holds one of the io threads.
     */
    public Executor location() {
        return location;
    }
}
