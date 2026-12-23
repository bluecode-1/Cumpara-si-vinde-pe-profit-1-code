package ro.profitnet.app.feature.onboarding.ui.code;

/**
 * A countdown to a deadline on the wall clock, abstracted so the view models can be tested
 * without a Looper. The remaining time is always computed from the deadline, never from the
 * number of ticks, so it stays right after the app spent time in the background
 * (docs/06-flux-onboarding.md, 7.3).
 */
public interface Countdown {

    interface Listener {
        /** Called about once per second and finally with {@code 0}. */
        void onTick(int secondsRemaining);
    }

    /**
     * Starts counting down to {@code deadlineMillis} (epoch milliseconds), replacing any
     * countdown in progress. The listener is called at once with the current value.
     */
    void start(long deadlineMillis, Listener listener);

    void cancel();

    /** Whole seconds left until {@code deadlineMillis}, rounded up; never negative. */
    static int secondsUntil(long deadlineMillis, long nowMillis) {
        long remaining = deadlineMillis - nowMillis;
        if (remaining <= 0) {
            return 0;
        }
        return (int) Math.min(Integer.MAX_VALUE, (remaining + 999) / 1000);
    }
}
