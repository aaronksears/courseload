import { firstName } from "../lib/schedule";

// "Me / Emma / Both" above the planners. Hidden until someone in the family shares something.
export default function PersonPicker({ others, who, setWho, className = "" }) {
  if (!others.length) return null;
  const options = [["me", "Me"], ...others.map((p) => [p.id, firstName(p.name)]), ["all", others.length > 1 ? "Everyone" : "Both"]];
  return (
    <div role="group" aria-label="Whose schedule" className={`flex w-full gap-1 overflow-x-auto rounded-full border border-line bg-wash/70 p-1 sm:w-fit ${className}`}>
      {options.map(([id, label]) => (
        <button
          key={id}
          type="button"
          aria-pressed={who === id}
          onClick={() => setWho(id)}
          className={`h-10 min-w-[5rem] flex-1 truncate rounded-full px-4 text-sm font-semibold transition ${who === id ? "bg-surface text-ink shadow-card" : "text-ink/60 hover:text-ink"}`}
        >
          {label}
        </button>
      ))}
    </div>
  );
}
