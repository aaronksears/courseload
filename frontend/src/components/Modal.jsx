import { useEffect, useRef } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, motion } from "framer-motion";
import { X } from "lucide-react";
import { useDialogFocus } from "../lib/dialogFocus";
import { useLayout } from "../lib/layout";
import Sheet from "../touch/Sheet";

// In the touch layout every dialog becomes a bottom sheet (src/touch/Sheet.jsx).
export default function Modal(props) {
  const { touch } = useLayout();
  if (touch) return <Sheet open={props.open} onClose={props.onClose} title={props.title}>{props.children}</Sheet>;
  return <DesktopModal {...props} />;
}

function DesktopModal({ open, onClose, title, children, wide }) {
  const ref = useRef(null);
  useDialogFocus(ref, open);
  // Esc closes the dialog on top (keyboard shortcuts pause while one is open).
  useEffect(() => {
    if (!open) return;
    const onKey = (e) => {
      const all = document.querySelectorAll("[data-modal-open]");
      const onTop = !ref.current || all[all.length - 1] === ref.current;
      if (e.key === "Escape" && !e.defaultPrevented && onTop) {
        e.preventDefault();
        onClose();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [open, onClose]);

  // Rendered into <body> so a dialog opened from inside another one still covers the screen.
  return createPortal(
    <AnimatePresence>
      {open && (
        <motion.div
          ref={ref}
          tabIndex={-1}
          data-modal-open
          role="dialog"
          aria-modal="true"
          aria-label={title}
          className="fixed inset-0 z-50 outline-none flex items-center justify-center bg-ink/30 p-4 backdrop-blur-sm"
          initial={{ opacity: 0 }}
          animate={{ opacity: 1 }}
          exit={{ opacity: 0 }}
          onMouseDown={(e) => {
            if (e.target === e.currentTarget) onClose();
          }}
        >
          <motion.div
            initial={{ opacity: 0, y: 16, scale: 0.97 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={{ opacity: 0, y: 10, scale: 0.97 }}
            transition={{ type: "spring", duration: 0.35, bounce: 0.25 }}
            className={`max-h-[90vh] w-full ${wide ? "max-w-2xl" : "max-w-md"} overflow-y-auto rounded-card border border-line bg-surface p-6 shadow-lift`}
          >
            <div className="mb-4 flex items-center justify-between">
              <h2 className="font-display text-xl text-ink">{title}</h2>
              <button
                onClick={onClose}
                aria-label="Close" className="icon-btn"
              >
                <X size={18} />
              </button>
            </div>
            {children}
          </motion.div>
        </motion.div>
      )}
    </AnimatePresence>,
    document.body
  );
}
