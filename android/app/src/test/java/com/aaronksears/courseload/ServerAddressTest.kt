package com.aaronksears.courseload

import org.junit.Assert.*
import org.junit.Test

class ServerAddressTest {
    private fun ok(s: String) = ServerAddress.parse(s).getOrThrow()

    @Test fun fillsInTheRest() {
        assertEquals("https://hw.example.com", ok(" hw.example.com/ "))
        assertEquals("https://hw.example.com", ok("https://HW.example.com/login"))
        assertEquals("http://192.168.1.20:8000", ok("192.168.1.20:8000"))
        assertEquals("http://homelab.local", ok("homelab.local"))
    }

    @Test fun passwordsNeverGoOverPlainHttpToTheInternet() {
        for (bad in listOf("http://hw.example.com", "http://8.8.8.8", "ftp://x.com", "", "https://me:pw@x.com", "not an address"))
            assertTrue(bad, ServerAddress.parse(bad).isFailure)
        assertFalse(ServerAddress.isHome("192.168.1.evil.com"))
        assertFalse(ServerAddress.isHome("172.32.0.1"))
    }
}
