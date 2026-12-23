import { createContext, useContext, useEffect, useState } from "react";
import { inAndroidApp } from "./androidApp";

// Which layout this device gets. Phones and tablets (a touch screen with no
// mouse) get the touch layout in src/touch/; everything else gets the desktop
// layout. The choice is per device, so it lives in localStorage, not the account.
// "?layout=touch" or "?layout=desktop" in the address also sets it.
const KEY = "courseload.layout";
const QUERY = "(hover: none) and (pointer: coarse)";

const LayoutContext = createContext({ touch: false, choice: "auto", setChoice: () => {}, hasTouch: false });
export const useLayout = () => useContext(LayoutContext);

function readChoice() {
  const fromUrl = new URLSearchParams(window.location.search).get("layout");
  if (["auto", "touch", "desktop"].includes(fromUrl)) {
    localStorage.setItem(KEY, fromUrl);
    return fromUrl;
  }
  return localStorage.getItem(KEY) || "auto";
}

export function LayoutProvider({ children }) {
  const [choice, setChoiceState] = useState(readChoice);
  const [autoTouch, setAutoTouch] = useState(() => window.matchMedia(QUERY).matches);

  useEffect(() => {
    const mq = window.matchMedia(QUERY);
    const on = () => setAutoTouch(mq.matches);
    mq.addEventListener("change", on);
    return () => mq.removeEventListener("change", on);
  }, []);

  // The Android app always uses the touch layout: its tab bar drives those screens.
  const touch = inAndroidApp() || choice === "touch" || (choice === "auto" && autoTouch);

  // index.css scopes its touch-only rules to html[data-layout="touch"].
  useEffect(() => {
    document.documentElement.dataset.layout = touch ? "touch" : "desktop";
  }, [touch]);

  const setChoice = (v) => {
    localStorage.setItem(KEY, v);
    setChoiceState(v);
  };

  const hasTouch = typeof navigator !== "undefined" && navigator.maxTouchPoints > 0;

  return <LayoutContext.Provider value={{ touch, choice, setChoice, autoTouch, hasTouch }}>{children}</LayoutContext.Provider>;
}
