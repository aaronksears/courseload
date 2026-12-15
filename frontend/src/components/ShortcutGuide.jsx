import { Link } from "react-router-dom";
import Modal from "./Modal";
import Kbd from "./Kbd";
import { ACTIONS, GROUPS, useShortcuts } from "../lib/shortcuts";

// The "?" overlay: every shortcut, grouped. Changing them lives in Settings.
export default function ShortcutGuide() {
  const { helpOpen, setHelpOpen, keysFor, enabled } = useShortcuts();
  const close = () => setHelpOpen(false);
  return (
    <Modal open={helpOpen} onClose={close} title="Keyboard shortcuts" wide>
      {!enabled && <p className="alert-error mb-4">Shortcuts are turned off. Turn them on in Settings.</p>}
      <div className="grid gap-x-8 gap-y-5 sm:grid-cols-2">
        {GROUPS.map((g) => (
          <div key={g}>
            <p className="eyebrow mb-2">{g}</p>
            <ul className="space-y-1.5">
              {ACTIONS.filter((a) => a.group === g).map((a) => (
                <li key={a.id} className="flex items-center justify-between gap-3 text-sm text-ink/80">
                  {a.label}
                  <Kbd keys={keysFor(a.id)} />
                </li>
              ))}
            </ul>
          </div>
        ))}
      </div>
      <p className="mt-6 text-xs text-ink/60">
        Press Esc to close.{" "}
        <Link to="/settings#shortcuts" onClick={close} className="font-semibold text-accent hover:underline">
          Change shortcuts in Settings
        </Link>
      </p>
    </Modal>
  );
}
