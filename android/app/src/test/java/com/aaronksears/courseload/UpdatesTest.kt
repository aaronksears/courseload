package com.aaronksears.courseload

import android.content.pm.PackageInstaller
import org.junit.Assert.*
import org.junit.Test

class UpdatesTest {
    @Test fun cancellingSaysNothing() = assertNull(Updates.reason(PackageInstaller.STATUS_FAILURE_ABORTED, "INSTALL_FAILED_ABORTED: User rejected permissions", true))
    @Test fun blockedByThePhoneSaysSo() {
        for (s in listOf(PackageInstaller.STATUS_FAILURE_ABORTED, PackageInstaller.STATUS_FAILURE_BLOCKED)) {
            assertTrue(Updates.reason(s, "INSTALL_FAILED_VERIFICATION_FAILURE", true)!!.contains("Auto Blocker"))
            assertFalse(Updates.reason(s, null, false)!!.contains("Auto Blocker"))
        }
    }
    @Test fun installedSaysNothing() = assertNull(Updates.reason(PackageInstaller.STATUS_SUCCESS, null, true))
    @Test fun anythingElseKeepsAndroidsWords() = assertEquals("The update didn't install. Odd.", Updates.reason(PackageInstaller.STATUS_FAILURE, "Odd.", false))
}
