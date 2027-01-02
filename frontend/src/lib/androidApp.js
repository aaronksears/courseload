import { useCallback, useEffect, useState } from "react";

// The CourseLoad Android app (android/) shows this website and adds its own tab
// bar, recorder and notifications. It puts `window.courseloadAndroid` on the
// server's own pages: we post JSON to it and it posts JSON back. In a browser it
// doesn't exist, and everything that uses this hides itself.
const port = () => (typeof window !== "undefined" ? window.courseloadAndroid || null : null);
export const inAndroidApp = () => !!port();
// Recording from this page works in the Mac app and the Android app.
export const canRecord = () => inAndroidApp() || (typeof window !== "undefined" && !!window.courseloadMac);

const waiting = new Map();
const listeners = new Set();
let nextId = 1;
let attached = false;

export function handleMessage(raw) {
  let msg;
  try {
    msg = JSON.parse(raw);
  } catch {
    return;
  }
  if (msg.id && waiting.has(msg.id)) {
    const { resolve, reject } = waiting.get(msg.id);
    waiting.delete(msg.id);
    if (msg.error) reject(new Error(msg.error));
    else resolve(msg.result);
    return;
  }
  listeners.forEach((fn) => fn(msg));
}

function attach() {
  if (attached || !port()) return;
  attached = true;
  port().addEventListener("message", (e) => handleMessage(e.data));
}

export function androidSend(type, payload) {
  if (!port()) return;
  attach();
  port().postMessage(JSON.stringify({ type, ...payload }));
}

export function androidRequest(type, payload) {
  if (!port()) return Promise.reject(new Error("Only available in the CourseLoad Android app"));
  attach();
  const id = nextId++;
  return new Promise((resolve, reject) => {
    waiting.set(id, { resolve, reject });
    port().postMessage(JSON.stringify({ id, type, ...payload }));
  });
}

export function onAndroidEvent(fn) {
  attach();
  listeners.add(fn);
  return () => listeners.delete(fn);
}

// Open the recorder: the app's own Record screen on Android, the Record page on the Mac.
export function openRecorder(navigate, { classId, recordingId, title } = {}) {
  if (inAndroidApp()) {
    androidSend("record", { classId, recordingId, title });
    return;
  }
  const q = new URLSearchParams();
  if (recordingId) q.set("recording", recordingId);
  if (classId) q.set("class", classId);
  if (title) q.set("title", title);
  navigate(`/record${q.size ? `?${q}` : ""}`);
}

// The app's own settings: { version, build, frost (the new style is on), digest, allowMobileData, uploadDuringClass, batteryOk, uploads, update }.
export function useAndroidState() {
  const [state, setState] = useState(null);
  const refresh = useCallback(() => (inAndroidApp() ? androidRequest("state").then(setState).catch(() => {}) : Promise.resolve()), []);
  useEffect(() => {
    if (!inAndroidApp()) return undefined;
    refresh();
    const off = onAndroidEvent((m) => m.event === "state" && setState(m.state));
    const onShow = () => document.visibilityState === "visible" && refresh();
    document.addEventListener("visibilitychange", onShow);
    return () => { off(); document.removeEventListener("visibilitychange", onShow); };
  }, [refresh]);
  return { available: inAndroidApp(), state, refresh, set: (patch) => androidRequest("settings.set", patch).then(setState) };
}

const COLORS = ["paper", "surface", "ink", "line", "wash", "accent", "accent-ink", "bloom", "danger", "success"];
export function themeColors(style) {
  return Object.fromEntries(COLORS.map((c) => [c, style.getPropertyValue(`--${c}`).trim()]));
}
