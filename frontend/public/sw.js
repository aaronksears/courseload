/* CourseLoad service worker.
 *
 * Makes the app installable and keeps the last data you saw readable offline:
 * - The page shell and built assets are cached, so the app opens with no signal.
 * - GET /api requests go to the network first; the latest answer is saved and
 *   served when the network is down (read-only offline viewing).
 * - Anything that changes data (POST/PUT/DELETE) always goes to the network.
 *
 * Bump VERSION to drop old caches after a change to this file.
 */
const VERSION = "v1";
const SHELL = `courseload-shell-${VERSION}`;
const DATA = `courseload-data-${VERSION}`;
const SHELL_URLS = ["/", "/manifest.webmanifest", "/favicon.svg", "/icon-192.png", "/icon-512.png"];

self.addEventListener("install", (event) => {
  event.waitUntil(caches.open(SHELL).then((c) => c.addAll(SHELL_URLS)).then(() => self.skipWaiting()));
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== SHELL && k !== DATA).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

// Signing out clears saved data so the next person on this device can't read it.
self.addEventListener("message", (event) => {
  if (event.data === "clear-data") event.waitUntil(caches.delete(DATA));
});

async function networkFirst(request, cacheName) {
  const cache = await caches.open(cacheName);
  try {
    const res = await fetch(request);
    if (res.ok) cache.put(request, res.clone());
    return res;
  } catch (err) {
    const hit = await cache.match(request);
    if (hit) {
      const headers = new Headers(hit.headers);
      headers.set("X-CourseLoad-Offline", "1");
      return new Response(hit.body, { status: hit.status, statusText: hit.statusText, headers });
    }
    throw err;
  }
}

async function cacheFirst(request) {
  const cache = await caches.open(SHELL);
  const hit = await cache.match(request);
  if (hit) return hit;
  const res = await fetch(request);
  if (res.ok) cache.put(request, res.clone());
  return res;
}

self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET") return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return; // fonts and other sites: browser default

  if (url.pathname.startsWith("/api/")) {
    // File downloads, health checks and app updates are never served stale.
    if (/^\/api\/(files|update|health)\b/.test(url.pathname)) return;
    event.respondWith(networkFirst(request, DATA));
    return;
  }
  if (/^\/(android|ios)\//.test(url.pathname)) return; // app downloads
  if (request.mode === "navigate") {
    // Every page is the same index.html; keep the newest copy for offline starts.
    event.respondWith(
      networkFirst(request, SHELL).catch(() => caches.match("/", { cacheName: SHELL }))
    );
    return;
  }
  if (url.pathname.startsWith("/assets/")) {
    // Built files have a content hash in their name, so a cached copy is always right.
    event.respondWith(cacheFirst(request));
  }
});

// Notifications from the server (the morning digest). The payload is
// { title, body, path, tag }; tapping it opens that page.
self.addEventListener("push", (event) => {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch {
    data = { body: event.data?.text() || "" };
  }
  event.waitUntil(
    self.registration.showNotification(data.title || "CourseLoad", {
      body: data.body || "",
      icon: "/icon-192.png",
      badge: "/icon-192.png",
      tag: data.tag || undefined,
      data: { path: data.path || "/" },
    })
  );
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const path = event.notification.data?.path || "/";
  const target = new URL(path, self.location.origin).href;
  event.waitUntil(
    self.clients.matchAll({ type: "window", includeUncontrolled: true }).then((list) => {
      const open = list.find((c) => c.url.startsWith(self.location.origin));
      if (open) return open.focus().then((c) => c.navigate?.(target) || c);
      return self.clients.openWindow(target);
    })
  );
});
