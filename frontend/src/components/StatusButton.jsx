import { Check } from "lucide-react";
import { STATUS } from "../lib/constants";

const order = ["not_started", "in_progress", "done"];

// Empty ring = not started, half-filled ring = in progress, filled with a check = done.
export default function StatusButton({ status, onChange, size = 22, name }) {
  const next = () => {
    const idx = order.indexOf(status);
    onChange(order[(idx + 1) % order.length]);
  };

  const info = STATUS[status] || STATUS.not_started;

  return (
    <button
      type="button"
      onPointerDown={(e) => e.stopPropagation()}
      onClick={(e) => {
        e.stopPropagation();
        next();
      }}
      title={`${info.label}. Click to change`}
      data-row-status
      aria-label={`${name ? `${name}, status` : "Status"}: ${info.label}. Click to change`}
      className="relative flex flex-shrink-0 items-center justify-center overflow-hidden rounded-full transition hover:scale-110"
      style={{
        width: size,
        height: size,
        backgroundColor: status === "done" ? info.color : "transparent",
        border: `2px solid ${info.color}`,
        color: "white",
      }}
    >
      {status === "in_progress" && (
        <span className="absolute inset-y-0 left-0 w-1/2" style={{ backgroundColor: info.color }} />
      )}
      {status === "done" && <Check size={size * 0.6} strokeWidth={3} />}
    </button>
  );
}
