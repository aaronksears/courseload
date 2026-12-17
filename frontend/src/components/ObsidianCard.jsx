import { useMemo, useState } from "react";
import { Download, NotebookPen } from "lucide-react";
import { useData } from "../context/DataContext";

// Settings > Recordings: download lectures as an Obsidian vault of linked notes.
export default function ObsidianCard() {
  const { allClasses } = useData();
  const terms = useMemo(() => [...new Set(allClasses.map((c) => c.term).filter(Boolean))].sort().reverse(), [allClasses]);
  const [term, setTerm] = useState("");
  const [transcripts, setTranscripts] = useState(false);
  const params = new URLSearchParams();
  if (term) params.set("term", term);
  if (transcripts) params.set("transcripts", "true");
  const qs = params.toString();

  return (
    <div id="obsidian" className="card scroll-mt-24 p-6">
      <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink">
        <NotebookPen size={17} /> Obsidian
      </h2>
      <p className="mb-4 text-sm text-ink/60">
        Download your lectures as linked Markdown notes: one note per lecture with its summary, one per topic with every
        moment it came up, and one per class. Unzip it into your vault (or open the folder as a new vault) and Obsidian's
        graph view shows how each class's topics connect. Times in the notes open the lecture in CourseLoad.
      </p>
      <div className="flex flex-wrap items-center gap-3">
        <select className="input !w-auto" value={term} onChange={(e) => setTerm(e.target.value)} aria-label="Which classes">
          <option value="">Every class</option>
          {terms.map((t) => <option key={t} value={t}>{t}</option>)}
        </select>
        <label className="flex items-center gap-2 text-sm text-ink/70">
          <input type="checkbox" checked={transcripts} onChange={(e) => setTranscripts(e.target.checked)} /> Include full transcripts
        </label>
        <a className="btn-primary" href={`/api/obsidian.zip${qs ? `?${qs}` : ""}`}>
          <Download size={16} /> Download vault
        </a>
      </div>
      <p className="mt-3 text-xs text-ink/45">Downloading again later replaces the same notes, so re-export after new lectures to keep the vault current.</p>
    </div>
  );
}
