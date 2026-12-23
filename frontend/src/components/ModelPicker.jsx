import { formatEstimate, formatTokens, summaryCost } from "../lib/usage";

// Pick the Claude model and speed for a summary, with what each would cost for
// a transcript this size. Click a price to choose it.
export default function ModelPicker({ settings, model, mode, onChange, tokensIn, tokensOut, count = 1, note }) {
  if (!settings?.models) return null;
  const modes = settings.modes || [];
  const chosenMode = modes.find((m) => m.id === mode);
  return (
    <div className="space-y-2">
      <div className="overflow-hidden rounded-xl border border-line">
        <table className="w-full text-sm" role="grid" aria-label="Model and speed">
          <thead className="bg-wash/60 text-left text-xs uppercase tracking-wide text-ink/50">
            <tr>
              <th className="px-3 py-2 font-semibold">Model</th>
              {modes.map((m) => (
                <th key={m.id} className="px-3 py-2 text-right font-semibold">{m.name}</th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-line/70">
            {settings.models.map((m) => (
              <tr key={m.id} className={m.id === model ? "bg-accent/5" : ""}>
                <td className="px-3 py-2">
                  <div className="font-semibold text-ink">{m.name}</div>
                  <div className="text-xs text-ink/55">{m.blurb}</div>
                </td>
                {modes.map((md) => {
                  const on = m.id === model && md.id === mode;
                  return (
                    <td key={md.id} className="px-2 py-2 text-right">
                      <button
                        type="button"
                        aria-pressed={on}
                        aria-label={`${m.name}, ${md.name}`}
                        onClick={() => onChange(m.id, md.id)}
                        className={`min-w-[4.5rem] rounded-lg px-2.5 py-1.5 tabular-nums transition ${
                          on ? "bg-accent font-semibold text-accent-ink shadow-sm" : "text-ink/75 hover:bg-ink/5 hover:text-ink"
                        }`}
                      >
                        {formatEstimate(summaryCost(m, md.id, tokensIn, tokensOut, count))}
                      </button>
                    </td>
                  );
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="text-xs text-ink/50">
        {chosenMode ? `${chosenMode.name}: ${chosenMode.blurb} ` : ""}
        {note || `Estimates for about ${formatTokens(tokensIn)} tokens in and ${formatTokens(tokensOut)} out; the real cost shows on the usage page afterwards.`}
      </p>
    </div>
  );
}
