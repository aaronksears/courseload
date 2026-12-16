import { useCallback, useEffect, useRef, useState } from "react";

// The CourseLoad Mac app puts `window.courseloadMac` on the page and sends live
// state as `courseload-native` events. In a normal browser neither exists, and
// everything that uses this hides itself.
export const macApp = () => (typeof window !== "undefined" ? window.courseloadMac || null : null);
export const inMacApp = () => !!macApp();

export async function macRequest(type, payload) {
  const m = macApp();
  if (!m) throw new Error("Only available in the CourseLoad Mac app");
  return m.request(type, payload || {});
}

// Live state from the Mac app: { recorder, engine, uploads, updater, reminders, version }.
// `onEvent` also sees one-off events (mark, uploaded, transcribed, notice).
export function useMacState(onEvent) {
  const [state, setState] = useState(null);
  const eventRef = useRef(onEvent);
  eventRef.current = onEvent;

  const refresh = useCallback(() => {
    if (!inMacApp()) return Promise.resolve(null);
    return macRequest("state").then((s) => { setState(s); return s; }).catch(() => null);
  }, []);

  useEffect(() => {
    if (!inMacApp()) return undefined;
    refresh();
    const handler = (e) => {
      const { type, ...data } = e.detail || {};
      if (type === "recorder" || type === "engine" || type === "updater") {
        setState((s) => ({ ...(s || {}), [type]: data }));
      } else if (type === "uploaded") {
        refresh();
      }
      eventRef.current?.(type, data);
    };
    window.addEventListener("courseload-native", handler);
    return () => window.removeEventListener("courseload-native", handler);
  }, [refresh]);

  return { available: inMacApp(), state, refresh };
}
