package com.aaronksears.courseload.frost

import com.aaronksears.courseload.Planner
import com.aaronksears.courseload.WebHost

/** Keeps the website's own page inside a Classic one in step with where you are. */
class Web(private val nav: Nav) {
    // The website's own page inside a Classic one: where it was sent, where it is, and how far its history had got.
    private var waiting: String? = null; private var webAt: String? = null; private var base = 0
    private var seen = java.lang.ref.WeakReference<WebHost>(null)
    fun show(web: WebHost, p: Page.Classic) {
        // A new one, after light and dark changed, is still on its first page.
        if (seen.get() !== web) { seen = java.lang.ref.WeakReference(web); webAt = null; base = 0 }
        if (!Planner.stale && !web.failed && webAt == p.at) { waiting = null; return }
        waiting = Nav.bare(p.at)
        // It loaded before something changed here, so it starts over.
        if (Planner.stale || webAt == null) { Planner.stale = false; web.reopen(p.at) } else web.go(p.at)
    }
    fun settled() { waiting = null }
    fun cleared() { base = 0 }
    /** The website says which page it's on. The ones this style has open here instead. */
    fun arrived(path: String, web: WebHost) {
        webAt = path; val p = nav.page as? Page.Classic ?: return
        if (waiting != null) { if (path == waiting) { waiting = null; webAt = p.at; base = web.depth }; return }
        // It leaves out what follows the "?", such as which part of a class is open.
        if (path == Nav.bare(p.at)) { webAt = p.at; return }
        if (path == "/" || path == "/week" || path == "/day" || path.startsWith("/recordings/") && !p.path.startsWith("/recordings/") || path.startsWith("/notes")) nav.open(path) else p.at = path
    }
    fun webBack(web: WebHost): Boolean = (!web.failed && waiting == null && web.depth > base && web.view.canGoBack()).also { if (it) web.view.goBack() }
    private fun Nav.bare(s: String) = s.substringBefore('?').substringBefore('#')
}
