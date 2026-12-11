package app.omux.android;

import org.junit.Test;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class AppUpdatesTest {
    @Test
    public void comparesStableVersionsNumerically() {
        assertTrue(AppUpdates.isNewer("0.10.0", "0.9.0"));
        assertTrue(AppUpdates.isNewer("1.0.0", "0.99.99"));
        assertFalse(AppUpdates.isNewer("1.0.0", "1.0.0"));
        assertFalse(AppUpdates.isNewer("1.0.0", "1.0.1"));
        assertFalse(AppUpdates.isNewer("1.0.1-beta.1", "1.0.0"));
        assertFalse(AppUpdates.isNewer("9999999999.0.0", "1.0.0"));
    }

    @Test
    public void rejectsCandidateWithMissingVersionComponent() {
        assertFalse(AppUpdates.isNewer("1.2", "1.0.0"));
    }

    @Test
    public void rejectsEmptyCandidateVersion() {
        assertFalse(AppUpdates.isNewer("", "1.0.0"));
    }

    @Test
    public void rejectsMalformedInstalledVersion() {
        assertFalse(AppUpdates.isNewer("2.0.0", "1.x.0"));
    }
}
