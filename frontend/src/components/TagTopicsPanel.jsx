import { useState } from "react";
import { Link } from "react-router-dom";
import { Loader2, Tags } from "lucide-react";
import { formatEstimate, summaryCost } from "../lib/usage";
import ModelPicker from "./ModelPicker";

// Choose a model for tagging topics, with the cost for this many lectures, then start.
export default function TagTopicsPanel({ settings, estimate, label, onStart, busy, compact = false }) {
  const [choice, setChoice] = useState(null);
  const [showPicker, setShowPicker] = useState(false);
  if (!settings) return null;
  if (!settings.has_key) {
    return (
      <p className="text-sm text-ink/65">
        To tag topics with Claude, add your Anthropic API key in{" "}
        <Link to="/settings#claude" className="font-semibold text-accent underline">Settings → Claude</Link>.
      </p>
    );
  }
  const model = choice?.model || settings.model;
  const mode = choice?.mode || settings.mode;
  const m = settings.models.find((x) => x.id === model);
  const md = settings.modes.find((x) => x.id === mode);
  const count = estimate?.count ?? 1;
  const cost = estimate && m ? summaryCost(m, mode, estimate.input_tokens, estimate.output_tokens, Math.max(1, count)) : null;
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-3">
        <button className={compact ? "btn-ghost" : "btn-primary"} onClick={() => onStart(model, mode)} disabled={busy || !count}>
          {busy ? <Loader2 size={16} className="animate-spin" /> : <Tags size={16} />} {label}
        </button>
        {cost !== null && (
          <span className="text-sm text-ink/55">
            {m.name}, {md?.name.toLowerCase()} · about {formatEstimate(cost)}{count > 1 ? ` for ${count} lectures` : ""}
          </span>
        )}
        <button type="button" className="text-sm font-semibold text-accent hover:underline" onClick={() => setShowPicker((v) => !v)}>
          {showPicker ? "Hide models" : "Change model"}
        </button>
      </div>
      {showPicker && estimate && (
        <ModelPicker
          settings={settings}
          model={model}
          mode={mode}
          onChange={(mo, mde) => setChoice({ model: mo, mode: mde })}
          tokensIn={estimate.input_tokens}
          tokensOut={estimate.output_tokens}
          count={Math.max(1, count)}
          note={`Estimates for ${count > 1 ? `${count} transcripts` : "this transcript"} (about ${Math.round(estimate.input_tokens / 1000)}k tokens in, ${Math.round(estimate.output_tokens / 1000)}k out). Haiku is plenty for tagging; Sonnet is better at judging emphasis.`}
        />
      )}
    </div>
  );
}
