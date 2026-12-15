import { Check, Circle, Clock } from "lucide-react";
import { STATUS } from "../lib/constants";

const order = ["not_started", "in_progress", "done"];

export default function StatusButton({ status, onChange, size = 22 }) {
  const next = () => {
    const idx = order.indexOf(status);
    onChange(order[(idx + 1) % order.length]);
  };

  const info = STATUS[status] || STATUS.not_started;
  const Icon = status === "done" ? Check : status === "in_progress" ? Clock : Circle;

  return (
    <button
      type="button"
      onClick={(e) => {
        e.stopPropagation();
        next();
      }}
      title={`${info.label} — click to change`}
      className="flex items-center justify-center rounded-full transition hover:scale-110"
      style={{
        width: size,
        height: size,
        backgroundColor: status === "done" ? info.color : "transparent",
        border: `2px solid ${info.color}`,
        color: status === "done" ? "white" : info.color,
      }}
    >
      <Icon size={size * 0.6} strokeWidth={3} />
    </button>
  );
}
