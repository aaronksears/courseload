package com.aaronksears.courseload

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.print.PrintManager
import android.provider.MediaStore
import android.webkit.*
import android.widget.Toast
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.app.NotificationCompat
import androidx.lifecycle.lifecycleScope
import androidx.webkit.JavaScriptReplyProxy
import androidx.webkit.URLUtilCompat
import androidx.webkit.WebViewCompat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

/**
 * The CourseLoad website inside the app. Only the server's own pages open here, and
 * only they can talk to the app (frontend/src/lib/androidApp.js); other links go to
 * the browser.
 */
@SuppressLint("SetJavaScriptEnabled")
class WebHost(private val activity: MainActivity, private val onMessage: (type: String, message: JSONObject, reply: (Any?, String?) -> Unit) -> Unit) {
    var failed by mutableStateOf(false) // the page couldn't load at all
    private var server: String? = null
    private var page: JavaScriptReplyProxy? = null // the loaded page, once it has said hello
    private var starting = false // opened from scratch, so Back shouldn't go to what was there before
    private var picking: ValueCallback<Array<Uri>>? = null

    val view = WebView(activity).apply {
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        settings.userAgentString += " CourseLoadAndroid/${BuildConfig.VERSION_CODE}"
        setBackgroundColor(activity.getColor(R.color.paper))
        overScrollMode = WebView.OVER_SCROLL_NEVER
        webViewClient = Client()
        webChromeClient = Chrome()
        setDownloadListener { url, _, disposition, mime, _ -> download(url, disposition, mime) }
    }

    /** Point the page and the recorder's sign-in at the same server and account. */
    fun open(address: String, token: String?, path: String = "/") {
        if (server != address) {
            server?.let { WebViewCompat.removeWebMessageListener(view, NAME) }
            WebViewCompat.addWebMessageListener(view, NAME, setOf(address)) { _, message, _, isMainFrame, proxy ->
                if (isMainFrame) message.data?.let { receive(it, proxy) }
            }
            server = address
        }
        page = null
        failed = false
        starting = true
        val secure = if (address.startsWith("https")) "; Secure" else ""
        val cookies = CookieManager.getInstance()
        val load = { cookies.flush(); view.loadUrl(address + path) }
        if (token == null) load()
        else cookies.setCookie(address, "$COOKIE=$token; Path=/; Max-Age=31536000; HttpOnly; SameSite=Lax$secure") { load() }
    }

    fun go(path: String) {
        val p = page
        if (p != null && !failed) p.postMessage(JSONObject().put("event", "navigate").put("path", path).toString())
        else Session.state.value?.let { open(it.server, it.token, path) }
    }

    /** Loads it from scratch, with the newest data. */
    fun reopen(path: String) { Session.state.value?.let { open(it.server, it.token, path) } }
    /** How many pages back there are. */
    val depth get() = view.copyBackForwardList().currentIndex
    var onCleared: () -> Unit = {}

    fun send(event: String, extra: JSONObject = JSONObject()) { page?.postMessage(extra.put("event", event).toString()) }

    fun clear() {
        page = null
        view.stopLoading()
        view.loadUrl("about:blank")
        view.clearHistory()
        CookieManager.getInstance().removeAllCookies(null)
        WebStorage.getInstance().deleteAllData() // the last account's saved pages
    }

    fun print() = activity.getSystemService(PrintManager::class.java).print("CourseLoad", view.createPrintDocumentAdapter("CourseLoad"), null)

    private fun receive(text: String, proxy: JavaScriptReplyProxy) {
        page = proxy
        val m = runCatching { JSONObject(text) }.getOrNull() ?: return
        val id = m.optInt("id", 0)
        onMessage(m.optString("type"), m) { result, error ->
            if (id > 0) activity.runOnUiThread { runCatching { proxy.postMessage(JSONObject().put("id", id).put("result", result).put("error", error).toString()) } }
        }
    }

    private fun ours(u: Uri): Boolean = server?.let { s -> Uri.parse(s).let { it.scheme == u.scheme && it.host.equals(u.host, true) && it.port == u.port } } == true

    private inner class Client : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val u = request.url
            if (ours(u)) return false
            if (request.isForMainFrame && u.scheme in listOf("https", "http", "mailto", "tel")) {
                runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW, u).addCategory(Intent.CATEGORY_BROWSABLE)) }
                    .onFailure { Toast.makeText(activity, "Nothing on this phone opens that link.", Toast.LENGTH_SHORT).show() }
            }
            return request.isForMainFrame
        }

        override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) { page = null }

        override fun onPageFinished(view: WebView, url: String?) {
            if (starting && url != null && ours(Uri.parse(url))) { starting = false; view.clearHistory(); onCleared() }
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (request.isForMainFrame && ours(request.url)) failed = true
        }

        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            // The web page ran out of memory. Start the screen again; a recording isn't affected.
            activity.recreate()
            return true
        }
    }

    private inner class Chrome : WebChromeClient() {
        override fun onShowFileChooser(view: WebView, callback: ValueCallback<Array<Uri>>, params: FileChooserParams): Boolean {
            picking?.onReceiveValue(null)
            picking = callback
            val types = params.acceptTypes.flatMap { it.split(",") }.map { it.trim() }.filter { it.isNotEmpty() }
            val mimes = types.mapNotNull { if (it.startsWith(".")) MimeTypeMap.getSingleton().getMimeTypeFromExtension(it.drop(1).lowercase()) else it }.distinct()
            val intent = Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE)
                .setType(mimes.singleOrNull() ?: "*/*")
                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, params.mode == FileChooserParams.MODE_OPEN_MULTIPLE)
            if (mimes.size > 1) intent.putExtra(Intent.EXTRA_MIME_TYPES, mimes.toTypedArray())
            return runCatching { activity.pickFiles.launch(intent) }.onFailure { picked(null) }.isSuccess
        }
    }

    fun picked(data: Intent?) {
        val clip = data?.clipData
        val uris = if (clip != null) (0 until clip.itemCount).map { clip.getItemAt(it).uri } else listOfNotNull(data?.data)
        picking?.onReceiveValue(uris.toTypedArray())
        picking = null
    }

    private fun download(url: String, disposition: String?, mime: String?) {
        val u = Uri.parse(url)
        if (!ours(u)) return
        val name = disposition?.let { URLUtilCompat.getFilenameFromContentDisposition(it) } ?: URLUtilCompat.guessFileName(url, null, mime)
        val cookie = CookieManager.getInstance().getCookie(url) ?: ""
        val note = nextDownload++
        toast("Downloading $name")
        // Not DownloadManager: since Android 17 it can't reach a server on the home network.
        activity.lifecycleScope.launch(Dispatchers.IO + NonCancellable) {
            val app = App.instance
            fun note(text: String) = NotificationCompat.Builder(app, App.CH_DOWNLOADS).setSmallIcon(R.drawable.ic_download).setContentTitle(name).setContentText(text)
            RecorderService.notify(app, note, note("Downloading").setProgress(0, 0, true).setOngoing(true).build())
            try {
                val file = save(url, cookie, name, mime)
                val open = Intent(Intent.ACTION_VIEW).setDataAndType(file, app.contentResolver.getType(file)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                RecorderService.notify(app, note, note("Saved to Downloads. Tap to open.").setAutoCancel(true)
                    .setContentIntent(PendingIntent.getActivity(app, note, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)).build())
                withContext(Dispatchers.Main) { toast("Saved to Downloads") }
            } catch (e: Exception) {
                RecorderService.notify(app, note, note("Couldn't be downloaded. Check your connection and try again.").setAutoCancel(true).build())
                withContext(Dispatchers.Main) { toast("$name couldn't be downloaded.") }
            }
        }
    }

    private fun toast(text: String) = Toast.makeText(activity.applicationContext, text, Toast.LENGTH_SHORT).show()

    private fun save(url: String, cookie: String, name: String, mime: String?): Uri {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 15_000
        c.readTimeout = 60_000
        c.instanceFollowRedirects = false // the sign-in cookie only goes to this server
        c.setRequestProperty("Cookie", cookie)
        val files = activity.applicationContext.contentResolver
        var item: Uri? = null
        try {
            if (c.responseCode != 200) throw IOException("HTTP ${c.responseCode}")
            val about = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name.replace('/', '-'))
                put(MediaStore.Downloads.MIME_TYPE, mime?.ifEmpty { null } ?: "application/octet-stream")
                put(MediaStore.Downloads.IS_PENDING, 1) // hidden until it's whole
            }
            item = files.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, about) ?: throw IOException("No storage")
            val copied = files.openOutputStream(item)!!.use { out -> c.inputStream.use { it.copyTo(out) } }
            if (c.contentLengthLong >= 0 && copied != c.contentLengthLong) throw IOException("Cut short")
            files.update(item, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
            return item
        } catch (e: Exception) {
            item?.let { files.delete(it, null, null) }
            throw e
        } finally {
            c.disconnect()
        }
    }

    companion object {
        private var nextDownload = 100 // notification numbers
        private const val NAME = "courseloadAndroid"
        private const val COOKIE = "hwt_session"
    }
}
