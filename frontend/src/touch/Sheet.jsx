import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, motion, useDragControls } from "framer-motion";
import { X } from "lucide-react";

// A panel that slides up from the bottom of the screen. Drag the handle (or the
// title bar) down, tap outside, or tap the X to close it. On a tablet it sits
// centered with a max width so it doesn't stretch edge to edge.
// Every dialog in the touch layout uses this, including the shared forms,
// because components/Modal.jsx hands off to it in touch mode.
export default function Sheet({ open, onClose, title, children, footer, tall = false, bare = false }) {
  const ref = useRef(null);
  const drag = useDragControls();
  // How much of the screen the on-screen keyboard covers, so the sheet sits above it.
  const [keyboard, setKeyboard] = useState(0);
  useEffect(() => {
    const vv = window.visualViewport;
    if (!open || !vv) return;
    const on = () => setKeyboard(Math.max(0, window.innerHeight - vv.height - vv.offsetTop));
    on();
    vv.addEventListener("resize", on);
    vv.addEventListener("scroll", on);
    return () => {
      vv.removeEventListener("resize", on);
      vv.removeEventListener("scroll", on);
    };
  }, [open]);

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
    // Keep the page behind from scrolling while the sheet is up.
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      window.removeEventListener("keydown", onKey);
      document.body.style.overflow = prev;
    };
  }, [open, onClose]);

  return createPortal(
    <AnimatePresence>
      {open && (
        <motion.div
          ref={ref}
          data-modal-open
          data-quickview-keep
          role="dialog"
          aria-modal="true"
          aria-label={title}
          className="fixed inset-0 z-50 flex items-end justify-center bg-ink/30 backdrop-blur-[2px] md:items-center md:p-6"
          style={{ bottom: keyboard }}
          initial={{ opacity: 0 }}
          animate={{ opacity: 1 }}
          exit={{ opacity: 0 }}
          onPointerDown={(e) => {
            if (e.target === e.currentTarget) onClose();
          }}
        >
          <motion.div
            drag="y"
            dragControls={drag}
            dragListener={false}
            dragConstraints={{ top: 0, bottom: 0 }}
            dragElastic={{ top: 0, bottom: 0.9 }}
            onDragEnd={(_, info) => {
              if (info.offset.y > 110 || info.velocity.y > 600) onClose();
            }}
            initial={{ y: "100%" }}
            animate={{ y: 0 }}
            exit={{ y: "100%" }}
            transition={{ type: "spring", damping: 32, stiffness: 340 }}
            className={`flex w-full max-w-xl flex-col overflow-hidden rounded-t-[1.75rem] border border-b-0 border-line bg-surface shadow-lift md:rounded-[1.75rem] md:border-b ${
              tall ? "h-[92dvh] md:h-[85dvh]" : "max-h-[92dvh] md:max-h-[85dvh]"
            }`}
          >
            <div className="flex-shrink-0 touch-none" onPointerDown={(e) => drag.start(e)}>
              <div className="flex justify-center pb-1 pt-2.5">
                <span className="h-1.5 w-11 rounded-full bg-ink/15" />
              </div>
              {!bare && (
                <div className="flex min-h-[3rem] items-center gap-3 px-5 pb-2">
                  <h2 className="min-w-0 flex-1 truncate font-display text-xl text-ink">{title}</h2>
                  <button
                    type="button"
                    onPointerDown={(e) => e.stopPropagation()}
                    onClick={onClose}
                    aria-label="Close"
                    className="-mr-2 inline-flex h-11 w-11 flex-shrink-0 items-center justify-center rounded-full text-ink/55 active:bg-wash"
                  >
                    <X size={20} />
                  </button>
                </div>
              )}
            </div>
            <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-5 pb-[calc(1.25rem+env(safe-area-inset-bottom))]">
              {children}
            </div>
            {footer && (
              <div className="flex-shrink-0 border-t border-line bg-surface px-5 pb-[calc(0.75rem+env(safe-area-inset-bottom))] pt-3">{footer}</div>
            )}
          </motion.div>
        </motion.div>
      )}
    </AnimatePresence>,
    document.body
  );
}
