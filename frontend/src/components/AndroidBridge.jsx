import { useEffect } from "react";
import { useLocation, useNavigate } from "react-router-dom";
import { useAuth } from "../context/AuthContext";
import { androidSend, inAndroidApp, onAndroidEvent, themeColors } from "../lib/androidApp";
import { openQuickAdd } from "./QuickAdd";

// Keeps the Android app's tab bar and colors in step with the page. Shows nothing.
export default function AndroidBridge() {
  const navigate = useNavigate();
  const { pathname } = useLocation();
  const { user } = useAuth();

  useEffect(() => {
    if (!inAndroidApp()) return undefined;
    return onAndroidEvent((m) => {
      if (m.event === "navigate") navigate(m.path);
      if (m.event === "quickAdd") openQuickAdd();
    });
  }, [navigate]);

  useEffect(() => {
    if (inAndroidApp()) androidSend("page", { path: pathname, signedIn: !!user });
  }, [pathname, user]);

  useEffect(() => {
    if (!inAndroidApp()) return undefined;
    let last = "";
    const send = () => {
      const colors = themeColors(getComputedStyle(document.documentElement));
      const now = JSON.stringify(colors);
      if (!colors.paper || now === last) return;
      last = now;
      androidSend("colors", { colors });
    };
    send();
    const obs = new MutationObserver(send);
    obs.observe(document.documentElement, { attributes: true, attributeFilter: ["style", "class", "data-theme"] });
    const mq = window.matchMedia("(prefers-color-scheme: dark)");
    mq.addEventListener("change", send);
    return () => { obs.disconnect(); mq.removeEventListener("change", send); };
  }, []);

  return null;
}
