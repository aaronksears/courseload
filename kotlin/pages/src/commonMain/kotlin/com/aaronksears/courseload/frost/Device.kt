package com.aaronksears.courseload.frost

import androidx.compose.runtime.*
import androidx.compose.ui.graphics.ImageBitmap
import com.aaronksears.courseload.Uploads
import com.aaronksears.courseload.core.*
import com.aaronksears.courseload.look.LookStore
import java.io.File
import java.io.InputStream
import kotlinx.coroutines.flow.StateFlow

/** What a phone and a PC each do their own way. The app sets `device` before it shows anything. */
interface Device {
    val store: Store
    val notes: NoteStore
    val looks: LookStore
    val sound: Sound
    /** "phone" or "PC", for messages. */
    val name: String
    /** Whose sign-in this is, and the server it's with. */
    val account: String?
    val server: String?
    val clock24: Boolean
    fun text(key: String): String?
    fun put(key: String, value: String?)
    fun flag(key: String, default: Boolean): Boolean
    fun put(key: String, value: Boolean)
    /** What can be thrown away, and what's kept until you sign out. */
    val cache: File
    val files: File
    /** The app is in front. */
    @Composable fun awake(): Boolean

    /** Asks for files. Run what it returns to open the system's own window. */
    @Composable fun picker(want: Want, got: (List<Picked>) -> Unit): () -> Unit
    /** Opens a file in another app, or offers it to one. Throws if nothing can. */
    fun open(f: File, type: String, send: Boolean)
    fun share(text: String)
    fun copy(text: String)
    /** A picture no wider than `wide` pixels needs. */
    fun picture(f: File, wide: Int): ImageBitmap
    /** A PDF's pages, `wide` pixels across. */
    fun pages(f: File, wide: Int, most: Int, tall: Float): List<ImageBitmap>

    /** Your own photo or video behind the app. */
    suspend fun own(p: Picked)
    fun noOwn()

    fun tools(): NoteTools
    @Composable fun Editor(id: String, text: String, tools: NoteTools)

    /** Recordings that haven't reached the server yet. */
    val uploads: StateFlow<Uploads>
    fun upload()
    /** Today's recording for a class, if there is one. */
    fun today(klass: String, date: String): String?

    /** This app's own name and number. */
    val version: String
    /** Whether this device shows the morning digest. Null where it can't. */
    val digest: Boolean?
    /** Asks to show notifications, and says if it may. */
    @Composable fun notices(got: (Boolean) -> Unit): () -> Unit
    suspend fun digest(on: Boolean)
    suspend fun digestTest()
    /** Switches about recording that this device has. */
    val recording: List<Option>
    fun signOut()

    /** A newer version is waiting. */
    val hasUpdate: Boolean
    suspend fun checkUpdates()
    /** A card when there's a newer version of the app. */
    @Composable fun Update()
}
/** A switch kept on this device. */
class Option(val key: String, val label: String, val default: Boolean)
lateinit var device: Device
val sound get() = device.sound

/** What kind of file to ask for. */
enum class Want { PHOTOS, BACKGROUND, FILES, FILE, SOUND, TABLE }
/** A file you chose, before it's read. */
interface Picked {
    val name: String; val type: String; val size: Long
    fun open(): InputStream
    /** The whole file, ready to send. */
    fun read(): Upload
    /** How long a recording is, in seconds. */
    fun length(): Double
}

/** Plays a lecture's parts as one long recording. */
interface Sound {
    val rates: List<Float>
    val rec: Recording?
    /** Seconds on the whole lecture's timeline. */
    val time: Double
    val playing: Boolean
    val rate: Float
    /** The lecture whose page is open. The same one again only brings its news. */
    fun show(r: Recording, className: String?)
    fun close()
    fun toggle()
    fun pause()
    fun skip(by: Double)
    fun speed(r: Float)
    /** Jumps to `t` seconds on the whole timeline. */
    fun seek(t: Double, play: Boolean = true)
}

/** Lets the formatting buttons reach the text. */
@Stable abstract class NoteTools {
    var on by mutableStateOf(NoteText.Active(false, false, null))
    var code by mutableStateOf(false)
    /** The formula the cursor is in, shown as it will look. Empty for one just started. */
    var formula by mutableStateOf<String?>(null)
    abstract fun style(s: NoteText.Style)
    abstract fun line(k: NoteMarkdown.Tool)
    /** Turns the selected words into code or a formula and back, or starts an empty one. */
    abstract fun mark(k: NoteText.Kind)
    abstract fun focus()
    abstract fun done()
}

/** Goes back to the classic style, where there is one. */
val LocalClassic = staticCompositionLocalOf<(() -> Unit)?> { null }

/** Where a file from the server goes before another app opens it. */
fun place(folder: String, name: String): File = File(File(device.cache, folder).apply { mkdirs() }, name.replace(Regex("[/\\\\:*?\"<>|\\p{Cntrl}]"), "-").trimStart('.').ifEmpty { "file" }.takeLast(120))
/** Gets a file from the server and opens it in another app, or offers it to one. */
suspend fun pass(from: String, name: String, type: String, send: Boolean) { val to = place("files/" + Integer.toHexString(from.hashCode()), name); if (store.ask { fetch(from, to); true } == null) return; runCatching { device.open(to, type, send) }.onFailure { store.say("Nothing on this ${device.name} opens that file.", true) } }
