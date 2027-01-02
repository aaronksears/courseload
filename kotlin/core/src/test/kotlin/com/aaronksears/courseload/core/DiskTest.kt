package com.aaronksears.courseload.core

import java.io.File
import org.junit.Assert.*
import org.junit.Test

class DiskTest {
    @Test fun `a new copy takes the old one's place`() { val old = File.createTempFile("old", ".json"); val new = File(old.path + ".new"); old.writeText("1"); new.writeText("2"); new.replace(old); assertEquals("2", old.readText()); assertFalse(new.exists()); old.delete() }
}
