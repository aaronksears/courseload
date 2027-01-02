package com.aaronksears.courseload.core

import java.io.File
import java.nio.file.AccessDeniedException
import java.nio.file.Files
import java.nio.file.StandardCopyOption.*

/** Takes the other file's place in one step. renameTo does that on Android and a Mac, but not on Windows. There, something reading the old file, like a virus scan, can also hold this up for a moment. */
fun File.replace(old: File) { for (n in 0..20) try { Files.move(toPath(), old.toPath(), REPLACE_EXISTING, ATOMIC_MOVE); return } catch (e: AccessDeniedException) { if (n == 20) throw e; Thread.sleep(25) } }
