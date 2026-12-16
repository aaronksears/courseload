// A row of tabs in the app's pill style. `tabs` is [{ id, label, icon }].
export default function Tabs({ tabs, value, onChange, className = "" }) {
  return (
    <div role="tablist" className={`segmented max-w-full overflow-x-auto text-sm ${className}`}>
      {tabs.map(({ id, label, icon: Icon, count }) => (
        <button
          key={id}
          role="tab"
          type="button"
          aria-selected={value === id}
          aria-pressed={value === id}
          onClick={() => onChange(id)}
          className="whitespace-nowrap"
        >
          {Icon && <Icon size={15} />} {label}
          {count ? <span className="ml-0.5 rounded-full bg-ink/10 px-1.5 text-[0.7rem] leading-4 text-ink/60">{count}</span> : null}
        </button>
      ))}
    </div>
  );
}
