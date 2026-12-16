package ro.profitnet.app.diagnostics;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertTrue;

import java.util.ArrayList;
import java.util.List;

import org.junit.Test;

import ro.profitnet.app.core.common.diagnostics.CrashReporter;

public class CrashHandlerTest {

    @Test
    public void reportsAsFatalThenHandsOverToThePreviousHandler() {
        List<String> calls = new ArrayList<>();
        RuntimeException crash = new RuntimeException("contains +40712345678");
        CrashReporter reporter = (error, fatal) -> {
            assertSame(crash, error);
            assertTrue(fatal);
            calls.add("reporter");
        };
        Thread.UncaughtExceptionHandler previous = (thread, error) -> {
            assertSame(crash, error);
            calls.add("previous");
        };

        new CrashHandler(reporter, previous).uncaughtException(Thread.currentThread(), crash);

        assertEquals(List.of("reporter", "previous"), calls);
    }

    @Test
    public void aFailingReporterDoesNotHideTheCrash() {
        List<Throwable> handed = new ArrayList<>();
        RuntimeException crash = new RuntimeException();

        new CrashHandler((error, fatal) -> {
            throw new IllegalStateException("reporter broken");
        }, (thread, error) -> handed.add(error)).uncaughtException(Thread.currentThread(), crash);

        assertEquals(List.of(crash), handed);
    }

    @Test
    public void installPutsItselfInFrontOfTheCurrentHandler() {
        Thread.UncaughtExceptionHandler original = Thread.getDefaultUncaughtExceptionHandler();
        try {
            CrashHandler handler = CrashHandler.install(CrashReporter.NONE);
            assertSame(handler, Thread.getDefaultUncaughtExceptionHandler());
        } finally {
            Thread.setDefaultUncaughtExceptionHandler(original);
        }
    }

    @Test
    public void loggerRecordsExceptionTypesButNeverMessages() {
        String types = AndroidAppLogger.typeOf(new IllegalStateException("+40712345678",
                new java.io.IOException("token abc")));

        assertEquals("java.lang.IllegalStateException <- java.io.IOException", types);
    }
}
