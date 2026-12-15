import { useEffect, useState } from "react";
import api from "./api";

// Registers public/sw.js in production builds (the dev server has no service worker).
export function registerServiceWorker() {
  if (!import.meta.env.PROD || !("serviceWorker" in navigator)) return;
  window.addEventListener("load", () => {
    navigator.serviceWorker.register("/sw.js").catch(() => {});
  });
}

// Drop the offline copy of this account's data (called on sign out).
export function clearOfflineData() {
  navigator.serviceWorker?.controller?.postMessage("clear-data");
}

// "Offline" is true when the browser says so or when the last API answer came
// from the service worker's saved copy instead of the server.
let servedFromCache = false;
const listeners = new Set();
const notify = () => listeners.forEach((fn) => fn());
api.interceptors.response.use(
  (res) => {
    const cached = res.headers?.["x-courseload-offline"] === "1";
    if (cached !== servedFromCache) {
      servedFromCache = cached;
      notify();
    }
    return res;
  },
  (err) => Promise.reject(err)
);

export function useOffline() {
  const [, force] = useState(0);
  useEffect(() => {
    const fn = () => force((n) => n + 1);
    listeners.add(fn);
    window.addEventListener("online", fn);
    window.addEventListener("offline", fn);
    return () => {
      listeners.delete(fn);
      window.removeEventListener("online", fn);
      window.removeEventListener("offline", fn);
    };
  }, []);
  return !navigator.onLine || servedFromCache;
}

// Chrome and Edge fire beforeinstallprompt when the app can be installed; keep it
// so Settings can show an Install button. Safari never fires it (Share menu instead).
let deferredPrompt = null;
const installListeners = new Set();
if (typeof window !== "undefined") {
  window.addEventListener("beforeinstallprompt", (e) => {
    e.preventDefault();
    deferredPrompt = e;
    installListeners.forEach((fn) => fn());
  });
  window.addEventListener("appinstalled", () => {
    deferredPrompt = null;
    installListeners.forEach((fn) => fn());
  });
}

export function useInstallPrompt() {
  const [, force] = useState(0);
  useEffect(() => {
    const fn = () => force((n) => n + 1);
    installListeners.add(fn);
    return () => installListeners.delete(fn);
  }, []);
  const installed =
    window.matchMedia?.("(display-mode: standalone)").matches || window.navigator.standalone === true;
  return {
    installed,
    canPrompt: !!deferredPrompt,
    prompt: async () => {
      if (!deferredPrompt) return false;
      deferredPrompt.prompt();
      const { outcome } = await deferredPrompt.userChoice;
      deferredPrompt = null;
      installListeners.forEach((fn) => fn());
      return outcome === "accepted";
    },
  };
}
