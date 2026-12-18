package ro.profitnet.app.core.common;

import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Executor;
import java.util.concurrent.FutureTask;
import java.util.concurrent.RejectedExecutionException;
import java.util.function.Consumer;
import java.util.function.Supplier;

/**
 * Runs blocking work off the main thread and hands the result back on the main thread, for one
 * owner (a view model). After {@link #cancel()} no result is delivered any more and work that
 * has not started yet is skipped, so a screen that is gone receives no late results and queues
 * no more work.
 *
 * <p>Work that is already running is <em>not</em> interrupted: it may be in the middle of a
 * token refresh, and abandoning a refresh after the server rotated the refresh token would end
 * the session.
 */
public final class BackgroundTasks {

    private final AppExecutors executors;
    private final Set<FutureTask<?>> running = ConcurrentHashMap.newKeySet();
    private volatile boolean cancelled;

    public BackgroundTasks(AppExecutors executors) {
        this.executors = executors;
    }

    /** Runs {@code work} on the io executor and passes its result to {@code onResult}. */
    public <T> void run(Supplier<T> work, Consumer<T> onResult) {
        run(executors.io(), work, onResult);
    }

    /** Like {@link #run(Supplier, Consumer)}, on the given executor. */
    public <T> void run(Executor executor, Supplier<T> work, Consumer<T> onResult) {
        if (cancelled) {
            return;
        }
        FutureTask<Void> task = new FutureTask<Void>(() -> {
            T result = work.get();
            executors.main().execute(() -> {
                if (!cancelled) {
                    onResult.accept(result);
                }
            });
        }, null) {
            @Override
            protected void done() {
                running.remove(this);
                if (!isCancelled()) {
                    rethrowFailure(this);
                }
            }
        };
        running.add(task);
        try {
            executor.execute(task);
        } catch (RejectedExecutionException e) {
            // The executor was shut down: there is nobody left to deliver a result to.
            running.remove(task);
        }
    }

    /** No result is delivered after this call; work that has not started is skipped. */
    public void cancel() {
        cancelled = true;
        for (FutureTask<?> task : running) {
            task.cancel(false);
        }
    }

    public boolean isCancelled() {
        return cancelled;
    }

    /**
     * FutureTask keeps an exception to itself; raise it again on the worker thread so that a
     * bug still reaches the crash handler, as it would without this class.
     */
    private static void rethrowFailure(FutureTask<?> task) {
        try {
            task.get();
        } catch (ExecutionException e) {
            Throwable cause = e.getCause();
            if (cause instanceof RuntimeException) {
                throw (RuntimeException) cause;
            }
            if (cause instanceof Error) {
                throw (Error) cause;
            }
            throw new IllegalStateException(cause);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
