import { describeKeys } from "../lib/shortcuts";

// Shows keys like "g d" as [G] then [D].
export default function Kbd({ keys, className = "" }) {
  const steps = describeKeys(keys);
  if (!steps.length) return <span className={`text-xs text-ink/45 ${className}`}>Not set</span>;
  return (
    <span className={`inline-flex items-center gap-1.5 ${className}`}>
      {steps.map((parts, i) => (
        <span key={i} className="inline-flex items-center gap-1">
          {i > 0 && <span className="text-[11px] text-ink/50">then</span>}
          {parts.map((p, j) => (
            <kbd
              key={j}
              className="inline-flex h-6 min-w-[1.5rem] items-center justify-center rounded-md border border-line border-b-2 bg-surface px-1.5 font-sans text-[11px] font-semibold text-ink/80"
            >
              {p}
            </kbd>
          ))}
        </span>
      ))}
    </span>
  );
}
