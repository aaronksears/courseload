import { useEffect, useRef } from "react";
import api from "../lib/api";
import { useAuth } from "../context/AuthContext";
import { useAppearance } from "../lib/theme";

const isHex = (c) => /^#[0-9a-f]{6}$/i.test(c || "");
const KEYS = ["paper", "surface", "ink", "accent", "bloom"];
const valid = (list) => (list || []).filter((p) => p?.id && KEYS.every((k) => isHex(p.colors?.[k])));
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// Keeps your custom palettes on the server, so every device you sign in on has them.
// The first time a device syncs, palettes made on it are added to your account;
// after that the server copy wins (so deleting one on a phone deletes it everywhere).
export default function PaletteSync() {
  const { user } = useAuth();
  const { prefs, update } = useAppearance();
  const ready = useRef(false);
  const lastSent = useRef(null);
  const timer = useRef(null);

  // Pull from the server when you sign in and whenever you come back to the tab.
  useEffect(() => {
    ready.current = false;
    if (!user) return;
    const flag = `courseload-palettes-synced:${user.id}`;
    let live = true;

    const pull = async (first) => {
      try {
        const server = valid((await api.get("/preferences/palettes")).data.palettes);
        if (!live) return;
        let next = server;
        if (first && !localStorage.getItem(flag)) {
          const local = valid(JSON.parse(localStorage.getItem("coursework-appearance") || "{}").customPalettes);
          next = [...server, ...local.filter((p) => !server.some((s) => s.id === p.id))];
          if (!same(next, server)) await api.put("/preferences/palettes", { palettes: next });
          localStorage.setItem(flag, "1");
        }
        lastSent.current = next;
        update((p) => (same(p.customPalettes, next) ? {} : { customPalettes: next }));
        ready.current = true;
      } catch {
        // Offline or the server is busy: keep what this device has and try again later.
      }
    };

    pull(true);
    const onVisible = () => document.visibilityState === "visible" && !timer.current && pull(false);
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      live = false;
      document.removeEventListener("visibilitychange", onVisible);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user?.id]);

  // Push edits (debounced, since the color pickers change on every drag).
  useEffect(() => {
    if (!user || !ready.current) return;
    const list = valid(prefs.customPalettes);
    if (same(list, lastSent.current)) return;
    clearTimeout(timer.current);
    timer.current = setTimeout(async () => {
      timer.current = null;
      try {
        await api.put("/preferences/palettes", { palettes: list });
        lastSent.current = list;
      } catch {
        // Will be sent with the next change.
      }
    }, 700);
  }, [prefs.customPalettes, user]);

  return null;
}
