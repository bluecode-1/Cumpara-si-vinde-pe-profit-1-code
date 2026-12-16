package ro.profitnet.app.feature.onboarding.ui.code;

import android.os.Handler;
import android.os.Looper;

import ro.profitnet.app.core.common.Clock;

/** {@link Countdown} on the main thread, re-reading the clock at every tick. */
public final class AndroidCountdown implements Countdown {

    private static final long SECOND_MILLIS = 1000;

    private final Clock clock;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private Runnable tick;

    public AndroidCountdown(Clock clock) {
        this.clock = clock;
    }

    @Override
    public void start(long deadlineMillis, Listener listener) {
        cancel();
        tick = new Runnable() {
            @Override
            public void run() {
                long now = clock.nowMillis();
                int seconds = Countdown.secondsUntil(deadlineMillis, now);
                listener.onTick(seconds);
                if (seconds > 0 && tick == this) {
                    // Wake up at the next whole second before the deadline.
                    long untilNextSecond = (deadlineMillis - now) % SECOND_MILLIS;
                    handler.postDelayed(this,
                            untilNextSecond == 0 ? SECOND_MILLIS : untilNextSecond);
                }
            }
        };
        tick.run();
    }

    @Override
    public void cancel() {
        if (tick != null) {
            handler.removeCallbacks(tick);
            tick = null;
        }
    }
}
