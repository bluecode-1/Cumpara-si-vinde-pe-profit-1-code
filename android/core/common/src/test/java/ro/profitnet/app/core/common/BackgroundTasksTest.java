package ro.profitnet.app.core.common;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;

import org.junit.Test;

public class BackgroundTasksTest {

    private final List<Runnable> io = new ArrayList<>();
    private final List<Runnable> location = new ArrayList<>();
    private final List<Runnable> main = new ArrayList<>();
    private final BackgroundTasks tasks =
            new BackgroundTasks(new AppExecutors(io::add, main::add, location::add));

    @Test
    public void theWorkRunsInTheBackgroundAndTheResultOnTheMainThread() {
        List<String> results = new ArrayList<>();
        tasks.run(() -> "done", results::add);
        assertEquals(1, io.size());
        assertTrue(main.isEmpty());

        io.remove(0).run();
        assertTrue(results.isEmpty());
        main.remove(0).run();

        assertEquals(List.of("done"), results);
    }

    @Test
    public void workCanBeSentToAnotherExecutor() {
        tasks.run(location::add, () -> 1, result -> { });

        assertEquals(1, location.size());
        assertTrue(io.isEmpty());
    }

    @Test
    public void afterCancelNoResultIsDelivered() {
        List<String> results = new ArrayList<>();
        tasks.run(() -> "late", results::add);
        io.remove(0).run();

        tasks.cancel();
        main.remove(0).run();

        assertTrue(results.isEmpty());
        assertTrue(tasks.isCancelled());
    }

    @Test
    public void workThatHasNotStartedIsSkippedAfterCancel() {
        AtomicInteger runs = new AtomicInteger();
        tasks.run(runs::incrementAndGet, result -> { });

        tasks.cancel();
        io.remove(0).run();

        assertEquals(0, runs.get());
        assertTrue(main.isEmpty());
    }

    @Test
    public void nothingIsQueuedAfterCancel() {
        tasks.cancel();

        tasks.run(() -> 1, result -> { });

        assertTrue(io.isEmpty());
    }

    @Test
    public void runningWorkIsNotInterrupted() throws Exception {
        ExecutorService executor = Executors.newSingleThreadExecutor();
        try {
            BackgroundTasks real = new BackgroundTasks(
                    new AppExecutors(executor, Runnable::run));
            CountDownLatch started = new CountDownLatch(1);
            CountDownLatch release = new CountDownLatch(1);
            AtomicBoolean interrupted = new AtomicBoolean();
            AtomicBoolean delivered = new AtomicBoolean();
            real.run(() -> {
                started.countDown();
                try {
                    release.await(5, TimeUnit.SECONDS);
                } catch (InterruptedException e) {
                    interrupted.set(true);
                }
                return Boolean.TRUE;
            }, delivered::set);
            assertTrue(started.await(5, TimeUnit.SECONDS));

            real.cancel();
            release.countDown();
            executor.shutdown();
            assertTrue(executor.awaitTermination(5, TimeUnit.SECONDS));

            assertFalse(interrupted.get());
            assertFalse(delivered.get());
        } finally {
            executor.shutdownNow();
        }
    }

    @Test
    public void aFailureInTheWorkIsNotSwallowed() {
        IllegalStateException bug = new IllegalStateException("bug");
        tasks.run(() -> {
            throw bug;
        }, result -> fail("no result expected"));

        try {
            io.remove(0).run();
            fail("The failure must reach the worker thread");
        } catch (IllegalStateException e) {
            assertSame(bug, e);
        }
    }
}
