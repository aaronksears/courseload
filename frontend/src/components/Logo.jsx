// Rainbow arch over a horizon line. The viewBox is cropped tight to the drawing
// so the mark centers cleanly next to text.
export default function Logo({ size = 32 }) {
  return (
    <svg width={size} height={size * 0.62} viewBox="1 13 38 23.5" fill="none" aria-hidden="true" className="flex-shrink-0">
      <path d="M6 30a14 14 0 0 1 28 0" stroke="rgb(var(--accent))" strokeWidth="3.2" strokeLinecap="round" />
      <path d="M12 30a8 8 0 0 1 16 0" stroke="rgb(var(--bloom))" strokeWidth="3.2" strokeLinecap="round" />
      <circle cx="20" cy="30" r="2.4" fill="rgb(var(--ink))" />
      <path d="M3 35h34" stroke="rgb(var(--ink))" strokeWidth="2" strokeLinecap="round" />
    </svg>
  );
}
