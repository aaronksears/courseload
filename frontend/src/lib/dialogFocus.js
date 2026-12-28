import { useEffect, useRef } from "react";

// While a dialog is open, everything behind it can't be focused or clicked, and the keyboard
// goes back to where it was afterwards. `ref` is the dialog's outer element, a child of <body>.
export function useDialogFocus(ref, open) {
  const from = useRef(null);
  const was = useRef(false);
  // Read while drawing, before a field inside the dialog takes the focus.
  if (open && !was.current) from.current = document.activeElement;
  was.current = open;

  useEffect(() => {
    const dialog = ref.current;
    if (!open || !dialog) return;
    const behind = [...document.body.children].filter((el) => el !== dialog && !el.inert && !el.hasAttribute("data-toast") && !/^(SCRIPT|STYLE)$/.test(el.tagName));
    for (const el of behind) el.inert = true;
    if (!dialog.contains(document.activeElement)) dialog.focus({ preventScroll: true });
    return () => {
      for (const el of behind) el.inert = false;
      if (from.current?.isConnected) from.current.focus({ preventScroll: true });
    };
  }, [open, ref]);
}
