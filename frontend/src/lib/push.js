import api from "./api";
import { inMacApp } from "./macApp";
import { inAndroidApp } from "./androidApp";

// Web Push: lets the server send notifications (the morning digest) to this
// browser or home-screen app, even when CourseLoad is closed.
//
// On iPhone and iPad this only works in the app added to the Home Screen
// (iOS 16.4 or later); Safari tabs don't have push at all.

export const isIOS = () =>
  /iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
export const isStandalone = () =>
  window.matchMedia?.("(display-mode: standalone)").matches || window.navigator.standalone === true;

// "ready", "install-first" (iOS Safari tab), "mac-app" or "android-app" (they show their own), or "unsupported".
export function pushSupport() {
  if (inMacApp()) return "mac-app";
  if (inAndroidApp()) return "android-app";
  const has = "serviceWorker" in navigator && "PushManager" in window && "Notification" in window;
  if (has) return "ready";
  if (isIOS() && !isStandalone()) return "install-first";
  return "unsupported";
}

export function deviceLabel() {
  const ua = navigator.userAgent;
  if (/iPhone/.test(ua)) return "iPhone";
  if (isIOS()) return "iPad";
  if (/Android/.test(ua)) return "Android";
  const browser = /Edg\//.test(ua) ? "Edge" : /Firefox\//.test(ua) ? "Firefox" : /Chrome\//.test(ua) ? "Chrome" : "Safari";
  const os = /Mac OS X/.test(ua) ? "Mac" : /Windows/.test(ua) ? "Windows" : "Linux";
  return `${browser} on ${os}`;
}

function keyBytes(base64url) {
  const pad = "=".repeat((4 - (base64url.length % 4)) % 4);
  const raw = atob((base64url + pad).replace(/-/g, "+").replace(/_/g, "/"));
  return Uint8Array.from(raw, (c) => c.charCodeAt(0));
}

async function registration() {
  // The service worker is only registered in production builds; wait at most 5s.
  return Promise.race([
    navigator.serviceWorker.ready,
    new Promise((_, reject) => setTimeout(() => reject(new Error("The app's offline helper isn't running. Reload the page and try again.")), 5000)),
  ]);
}

// The endpoint of this device's subscription, or null.
export async function currentEndpoint() {
  if (pushSupport() !== "ready") return null;
  try {
    const reg = await registration();
    const sub = await reg.pushManager.getSubscription();
    return sub?.endpoint || null;
  } catch {
    return null;
  }
}

// Ask for permission and register this device. Returns the new digest settings.
export async function enablePush() {
  const permission = await Notification.requestPermission();
  if (permission !== "granted") {
    throw new Error(
      isIOS()
        ? "Notifications are off for CourseLoad. Turn them on in the iPhone's Settings > Notifications > CourseLoad."
        : "Notifications are blocked for this site. Allow them in the browser's site settings."
    );
  }
  const reg = await registration();
  const { data } = await api.get("/push/key");
  let sub = await reg.pushManager.getSubscription();
  if (!sub) {
    sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: keyBytes(data.key) });
  }
  const res = await api.post("/push/subscriptions", { ...sub.toJSON(), label: deviceLabel() });
  return res.data;
}

// Remove a device. If it's this one, also drop the browser's subscription.
export async function removeDevice(device) {
  const mine = await currentEndpoint();
  if (mine && mine === device.endpoint) {
    const reg = await registration();
    (await reg.pushManager.getSubscription())?.unsubscribe().catch(() => {});
  }
  const res = await api.delete(`/push/subscriptions/${device.id}`);
  return res.data;
}
