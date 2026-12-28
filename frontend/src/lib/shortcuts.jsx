import { createContext, useCallback, useContext, useEffect, useRef, useState } from "react";
import { useNavigate } from "react-router-dom";

/* Keyboard shortcuts.
 *
 * Every action lives in ACTIONS with its default keys. To add one: add an entry
 * here, then call useShortcut("<id>", handler) in the component that does it.
 * It shows up in the Settings guide and can be remapped automatically.
 *
 * Keys are written as space-separated steps; each step is one key with optional
 * modifiers, e.g. "n", "?", "g d" (press g, then d), "shift+n", "mod+k"
 * (mod = Cmd on a Mac, Ctrl elsewhere).
 */
export const ACTIONS = [
  { id: "go-dashboard", group: "Go to", label: "Dashboard", keys: "g d" },
  { id: "go-week", group: "Go to", label: "Weekly planner", keys: "g w" },
  { id: "go-day", group: "Go to", label: "Daily planner", keys: "g t" },
  { id: "go-settings", group: "Go to", label: "Settings", keys: "g s" },
  { id: "go-recordings", group: "Go to", label: "Recordings", keys: "g r" },
  { id: "search", group: "Go to", label: "Search assignments and lectures", keys: "/" },
  { id: "new-assignment", group: "Create", label: "New assignment", keys: "n" },
  { id: "new-class", group: "Create", label: "New class", keys: "c" },
  { id: "quick-add", group: "Create", label: "Quick add", keys: "q" },
  { id: "prev", group: "Planners", label: "Previous week or day", keys: "[" },
  { id: "next", group: "Planners", label: "Next week or day", keys: "]" },
  { id: "today", group: "Planners", label: "Jump to today", keys: "t" },
  { id: "row-next", group: "Lists", label: "Next assignment", keys: "j" },
  { id: "row-prev", group: "Lists", label: "Previous assignment", keys: "k" },
  { id: "row-status", group: "Lists", label: "Change its status", keys: "x" },
  { id: "help", group: "Help", label: "Show keyboard shortcuts", keys: "?" },
];
export const GROUPS = [...new Set(ACTIONS.map((a) => a.group))];

const STORAGE_KEY = "courseload-shortcuts";
const SEQUENCE_MS = 1000;
export const IS_MAC = typeof navigator !== "undefined" && /mac|iphone|ipad/i.test(navigator.platform || navigator.userAgent);

// Turn a keydown event into one step string, like "g", "?", "shift+n" or "mod+k".
export function stepFromEvent(e) {
  const key = e.key;
  if (!key || ["Shift", "Control", "Alt", "Meta", "CapsLock", "Dead", "Unidentified"].includes(key)) return null;
  const mods = [];
  if (IS_MAC ? e.metaKey : e.ctrlKey) mods.push("mod");
  if (IS_MAC && e.ctrlKey) mods.push("ctrl");
  if (!IS_MAC && e.metaKey) mods.push("meta");
  if (e.altKey) mods.push("alt");
  let name;
  if (key.length === 1) {
    // Letters keep shift as a modifier; symbols like ? already include it.
    // With alt on a Mac the key is a special character, so use the physical key.
    const base = e.altKey && /^Key[A-Z]$/.test(e.code) ? e.code.slice(3) : key;
    if (/^[a-z]$/i.test(base)) {
      if (e.shiftKey) mods.push("shift");
      name = base.toLowerCase();
    } else name = base === " " ? "space" : base;
  } else {
    if (e.shiftKey) mods.push("shift");
    name = key.toLowerCase();
  }
  return [...mods, name].join("+");
}

const KEY_NAMES = { mod: IS_MAC ? "Cmd" : "Ctrl", ctrl: "Ctrl", meta: "Win", alt: IS_MAC ? "Option" : "Alt", shift: "Shift", space: "Space", arrowleft: "Left", arrowright: "Right", arrowup: "Up", arrowdown: "Down", escape: "Esc", enter: "Enter" };
// "g d" -> [["G"], ["D"]], "mod+k" -> [["Cmd", "K"]]
export function describeKeys(keys) {
  if (!keys) return [];
  return keys.split(" ").map((step) =>
    step.split("+").map((part) => KEY_NAMES[part] || (part.length === 1 ? part.toUpperCase() : part[0].toUpperCase() + part.slice(1)))
  );
}

function loadBindings() {
  try {
    return JSON.parse(localStorage.getItem(STORAGE_KEY) || "{}");
  } catch {
    return {};
  }
}

// Typing in a field, or a menu that wants arrow keys, never triggers shortcuts.
function isTyping(el) {
  if (!el) return false;
  const tag = el.tagName;
  return tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT" || el.isContentEditable;
}

// J and K go through the assignment rows on the page, starting with the first one in view.
function moveRow(step) {
  const rows = [...document.querySelectorAll("[data-row]")];
  const at = rows.indexOf(document.activeElement?.closest("[data-row]"));
  const row = at < 0 ? rows.find((r) => r.getBoundingClientRect().top >= 64) : rows[at + step];
  if (!row) return;
  row.querySelector("[data-row-open]").focus({ preventScroll: true });
  row.scrollIntoView({ block: "nearest" });
}

const ShortcutsContext = createContext(null);

export function ShortcutsProvider({ children }) {
  const navigate = useNavigate();
  const [saved, setSaved] = useState(loadBindings); // { enabled?: bool, keys: { id: "keys" | "" } }
  const [helpOpen, setHelpOpen] = useState(false);
  const [recording, setRecording] = useState(false); // Settings is capturing a new key; pause shortcuts
  const handlers = useRef({}); // id -> [fn, ...] (last registered wins)
  const pending = useRef({ steps: [], timer: null });

  const enabled = saved.enabled !== false;
  const custom = saved.keys || {};
  const keysFor = useCallback((id) => (id in custom ? custom[id] : ACTIONS.find((a) => a.id === id)?.keys || ""), [custom]);

  const persist = (next) => {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(next));
    setSaved(next);
  };
  const setEnabled = (on) => persist({ ...saved, enabled: on });
  // Assigning keys another action already uses takes them away from it.
  const setKeys = (id, keys) => {
    const next = { ...custom, [id]: keys };
    if (keys) for (const a of ACTIONS) if (a.id !== id && (a.id in next ? next[a.id] : a.keys) === keys) next[a.id] = "";
    persist({ ...saved, keys: next });
  };
  const resetKeys = (id) => {
    const next = { ...custom };
    if (id) delete next[id];
    persist({ ...saved, keys: id ? next : {} });
  };
  const conflictFor = (id, keys) => ACTIONS.find((a) => a.id !== id && keys && keysFor(a.id) === keys);

  const register = useCallback((id, fn) => {
    (handlers.current[id] ||= []).push(fn);
    return () => {
      handlers.current[id] = handlers.current[id].filter((f) => f !== fn);
    };
  }, []);

  // Actions that work on every page.
  useEffect(() => {
    const offs = [
      register("go-dashboard", () => navigate("/")),
      register("go-week", () => navigate("/week")),
      register("go-day", () => navigate("/day")),
      register("go-settings", () => navigate("/settings")),
      register("go-recordings", () => navigate("/recordings")),
      register("row-next", () => moveRow(1)),
      register("row-prev", () => moveRow(-1)),
      register("row-status", () => document.activeElement?.closest("[data-row]")?.querySelector("[data-row-status]")?.click()),
      register("help", () => setHelpOpen((o) => !o)),
    ];
    return () => offs.forEach((off) => off());
  }, [navigate, register]);

  useEffect(() => {
    if (!enabled || recording) return;
    const bindings = ACTIONS.map((a) => ({ id: a.id, keys: keysFor(a.id) })).filter((b) => b.keys);
    const run = (id) => {
      const list = handlers.current[id] || [];
      if (!list.length) return false;
      list[list.length - 1]();
      return true;
    };
    const onKey = (e) => {
      if (e.defaultPrevented || e.isComposing || isTyping(e.target)) return;
      // An open dialog owns the keyboard (it closes itself on Esc).
      if (document.querySelector("[data-modal-open]")) return;
      const step = stepFromEvent(e);
      if (!step) return;
      const p = pending.current;
      clearTimeout(p.timer);
      const typed = [...p.steps, step].join(" ");
      const exact = bindings.find((b) => b.keys === typed);
      const longer = bindings.some((b) => b.keys.startsWith(typed + " "));
      if (exact && !longer) {
        p.steps = [];
        if (run(exact.id)) e.preventDefault();
        return;
      }
      if (longer) {
        p.steps = [...p.steps, step];
        p.timer = setTimeout(() => {
          p.steps = [];
          if (exact) run(exact.id);
        }, SEQUENCE_MS);
        e.preventDefault();
        return;
      }
      // Not a binding: start over, letting this key begin a new sequence.
      p.steps = [];
      if (typed !== step) onKey(e);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [enabled, recording, keysFor]);

  return (
    <ShortcutsContext.Provider
      value={{ enabled, setEnabled, keysFor, setKeys, resetKeys, conflictFor, register, helpOpen, setHelpOpen, setRecording, custom }}
    >
      {children}
    </ShortcutsContext.Provider>
  );
}

export function useShortcuts() {
  return useContext(ShortcutsContext);
}

// Run `fn` when the action's keys are pressed, while this component is mounted.
export function useShortcut(id, fn) {
  const ctx = useContext(ShortcutsContext);
  const ref = useRef(fn);
  ref.current = fn;
  useEffect(() => {
    if (!ctx) return;
    return ctx.register(id, () => ref.current());
  }, [ctx?.register, id]);
}
