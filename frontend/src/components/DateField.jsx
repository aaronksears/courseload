import { useState } from "react";
import { X } from "lucide-react";

// A date that may be left out. Safari draws today's date in an empty date field, which looks
// filled in, so an empty one says "No date" until you're in it.
export default function DateField({ value, onChange, label, className = "" }) {
  const [focused, setFocused] = useState(false);
  const empty = !value && !focused;
  return (
    <span className={`relative block ${className}`}>
      <input
        type="date"
        aria-label={label}
        title={label}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        onFocus={() => setFocused(true)}
        onBlur={() => setFocused(false)}
        className={`input ${empty ? "date-empty" : ""} ${value ? "!pr-9" : ""}`}
      />
      {empty && <span aria-hidden="true" className="pointer-events-none absolute left-3.5 top-1/2 -translate-y-1/2 text-sm text-ink/70">No date</span>}
      {value && (
        <button type="button" onClick={() => onChange("")} aria-label="Clear the date" title="Clear the date" className="absolute right-1.5 top-1/2 inline-flex h-7 w-7 -translate-y-1/2 items-center justify-center rounded-full bg-surface text-ink/70 hover:text-ink">
          <X size={14} />
        </button>
      )}
    </span>
  );
}
