package ro.profitnet.app.core.database.onboarding;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import android.content.Context;

import androidx.room.Room;
import androidx.test.core.app.ApplicationProvider;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;

import ro.profitnet.app.core.database.ProfitNetDatabase;

/** The real Room DAO on an in-memory SQLite database (Robolectric). */
@RunWith(RobolectricTestRunner.class)
public class OnboardingProgressDaoTest {

    private static final int ROW = OnboardingProgressEntity.SINGLE_ROW_ID;

    private ProfitNetDatabase database;
    private OnboardingProgressDao dao;

    @Before
    public void setUp() {
        Context context = ApplicationProvider.getApplicationContext();
        database = Room.inMemoryDatabaseBuilder(context, ProfitNetDatabase.class)
                .allowMainThreadQueries()
                .build();
        dao = database.onboardingProgressDao();
    }

    @After
    public void tearDown() {
        database.close();
    }

    @Test
    public void emptyDatabaseHasNoProgress() {
        assertNull(dao.get());
    }

    @Test
    public void upsertReplacesTheSingleRow() {
        dao.upsert(new OnboardingProgressEntity(ROW, "CODE", "+40712345678", null, 1_000L));
        dao.upsert(new OnboardingProgressEntity(ROW, "NAME", null, "Ioana", 2_000L));

        OnboardingProgressEntity row = dao.get();
        assertEquals("NAME", row.step);
        assertNull(row.phone);
        assertEquals("Ioana", row.displayName);
        assertEquals(2_000L, row.updatedAtMillis);
    }

    @Test
    public void clearRemovesTheProgress() {
        dao.upsert(new OnboardingProgressEntity(ROW, "NAME", null, "Ioana", 1_000L));

        dao.clear();

        assertNull(dao.get());
    }

    @Test
    public void deleteUpdatedBeforeKeepsRowsWrittenAtOrAfterTheCutoff() {
        dao.upsert(new OnboardingProgressEntity(ROW, "CODE", "+40712345678", null, 5_000L));

        assertEquals(0, dao.deleteUpdatedBefore(5_000L));
        assertEquals("CODE", dao.get().step);

        assertEquals(1, dao.deleteUpdatedBefore(5_001L));
        assertNull(dao.get());
    }
}
