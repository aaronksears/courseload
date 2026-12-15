// App mark: a stack of three books (a "course load"). Uses theme colors so it
// follows the palette chosen in Settings. public/favicon.svg is the same drawing
// in the default colors.
export default function Logo({ size = 34 }) {
  return (
    <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true" className="flex-shrink-0">
      <rect x="6" y="27" width="29" height="8" rx="2.5" fill="rgb(var(--accent))" />
      <rect x="10" y="29.75" width="19" height="2.5" rx="1.25" fill="rgb(var(--accent-ink) / 0.55)" />
      <rect x="9" y="17.5" width="25" height="8" rx="2.5" fill="rgb(var(--bloom))" />
      <rect x="27" y="17.5" width="3" height="8" fill="rgb(var(--ink) / 0.25)" />
      <rect x="4" y="8" width="27" height="8" rx="2.5" fill="rgb(var(--ink))" />
      <rect x="8" y="10.75" width="15" height="2.5" rx="1.25" fill="rgb(var(--paper) / 0.6)" />
    </svg>
  );
}
