import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { CircleAlert, RotateCcw, Undo2, X } from "lucide-react";
import { TOAST_EVENT, TOAST_MS } from "../lib/toast";

export default function Toasts() {
  const [toast, setToast] = useState(null);
  const timer = useRef(null);
  const wait = () => {
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setToast(null), TOAST_MS);
  };
  useEffect(() => {
    const on = (e) => {
      setToast(e.detail);
      wait();
    };
    window.addEventListener(TOAST_EVENT, on);
    return () => {
      window.removeEventListener(TOAST_EVENT, on);
      clearTimeout(timer.current);
    };
  }, []);

  const Icon = toast?.error ? RotateCcw : Undo2;
  return createPortal(
    // Always on the page, so screen readers announce what appears in it.
    <div role="status" data-quickview-keep data-toast className="pointer-events-none fixed bottom-5 left-1/2 z-[60] w-max max-w-[calc(100vw-1.5rem)] -translate-x-1/2">
      {toast && (
        <div
          onMouseEnter={() => clearTimeout(timer.current)}
          onMouseLeave={wait}
          onFocus={() => clearTimeout(timer.current)}
          onBlur={wait}
          className="pointer-events-auto flex animate-pop items-center gap-3 rounded-full bg-ink px-4 py-2.5 text-sm text-paper shadow-lift"
        >
          {toast.error && <CircleAlert size={16} className="flex-shrink-0" aria-hidden="true" />}
          <span className="min-w-0 truncate">{toast.text}</span>
          {toast.action && (
            <button
              type="button"
              onClick={() => {
                setToast(null);
                toast.action.run();
              }}
              className="inline-flex flex-shrink-0 items-center gap-1 font-semibold underline-offset-2 hover:underline"
            >
              <Icon size={14} aria-hidden="true" /> {toast.action.label}
            </button>
          )}
          <button type="button" onClick={() => setToast(null)} aria-label="Dismiss" className="flex-shrink-0 text-paper/75 hover:text-paper">
            <X size={14} />
          </button>
        </div>
      )}
    </div>,
    document.body
  );
}
