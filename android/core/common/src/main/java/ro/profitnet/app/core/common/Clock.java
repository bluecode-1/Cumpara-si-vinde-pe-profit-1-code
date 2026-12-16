package ro.profitnet.app.core.common;

/** Source of the current wall-clock time; replaced in tests. */
public interface Clock {

    /** The device clock. */
    Clock SYSTEM = System::currentTimeMillis;

    /** Milliseconds since the Unix epoch. */
    long nowMillis();
}
