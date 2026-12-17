import { useCallback, useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import { ChevronDown, Download, Gauge, List, Loader2, Network, Pencil, Search, Tags, X } from "lucide-react";
import api from "../lib/api";
import { formatShortDate } from "../lib/recordingDates";
import { formatTimestamp } from "../lib/recordings";
import { filterTopics, levelLabel, sortTopics } from "../lib/topics";
import ConceptMap from "./ConceptMap";
import TagTopicsPanel from "./TagTopicsPanel";
import { EmphasisDots } from "./LectureTopics";

function Meter({ level, color }) {
  return (
    <span className="flex w-28 flex-shrink-0 items-center gap-2" title={`${levelLabel(level)} (${level} of 100)`}>
      <span className="h-1.5 flex-1 overflow-hidden rounded-full bg-ink/10">
        <span className="block h-full rounded-full" style={{ width: `${Math.max(4, level)}%`, backgroundColor: color }} />
      </span>
    </span>
  );
}

// One topic: what it is, what it connects to, and every lecture moment that covers it.
export function TopicDetail({ topic, overview, onSelect, onRenamed }) {
  const [renaming, setRenaming] = useState(false);
  const [name, setName] = useState(topic.name);
  const [error, setError] = useState(null);
  useEffect(() => { setName(topic.name); setRenaming(false); setError(null); }, [topic.id, topic.name]);
  const byId = useMemo(() => Object.fromEntries(overview.topics.map((t) => [t.id, t])), [overview.topics]);
  const related = overview.links
    .filter((l) => l.a === topic.id || l.b === topic.id)
    .map((l) => ({ other: byId[l.a === topic.id ? l.b : l.a], how: l.how }))
    .filter((r) => r.other);

  const save = async (e) => {
    e.preventDefault();
    setError(null);
    try {
      const r = await api.patch(`/topics/${topic.id}`, { name });
      setRenaming(false);
      onRenamed(r.data.id);
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't rename it.");
    }
  };

  return (
    <div className="space-y-4">
      {renaming ? (
        <form onSubmit={save} className="space-y-2">
          <input className="input" value={name} onChange={(e) => setName(e.target.value)} autoFocus />
          <p className="text-xs text-ink/50">Use another topic's name to merge the two.</p>
          <div className="flex gap-2">
            <button type="submit" className="btn-primary !py-1.5 text-sm">Save</button>
            <button type="button" className="btn-ghost !py-1.5 text-sm" onClick={() => setRenaming(false)}>Cancel</button>
          </div>
          {error && <p className="alert-error">{error}</p>}
        </form>
      ) : (
        <div>
          <div className="flex items-start justify-between gap-2">
            <h3 className="font-display text-xl text-ink">{topic.name}</h3>
            <button className="icon-btn !h-8 !w-8" onClick={() => setRenaming(true)} title="Rename or merge" aria-label="Rename"><Pencil size={14} /></button>
          </div>
          {topic.description && <p className="mt-1 text-sm text-ink/65">{topic.description}</p>}
          <p className="mt-2 text-xs text-ink/50">
            {levelLabel(topic.level)} · about {Math.max(1, Math.round(topic.minutes))} min over {topic.lectures.length} lecture{topic.lectures.length === 1 ? "" : "s"}
            {topic.exam ? " · came up for a test" : ""}
          </p>
        </div>
      )}

      {related.length > 0 && (
        <div>
          <p className="mb-1.5 text-xs font-semibold uppercase tracking-wide text-ink/45">Connected to</p>
          <div className="flex flex-wrap gap-1.5">
            {related.map(({ other, how }) => (
              <button key={other.id} onClick={() => onSelect(other.id)} className="rounded-full border border-line px-2.5 py-1 text-xs text-ink/75 transition hover:border-accent/40 hover:text-accent" title={how}>
                {other.name}{how ? <span className="text-ink/40"> · {how}</span> : null}
              </button>
            ))}
          </div>
        </div>
      )}

      <div>
        <p className="mb-1.5 text-xs font-semibold uppercase tracking-wide text-ink/45">In lectures</p>
        <ul className="space-y-2.5">
          {topic.lectures.map((l) => (
            <li key={l.recording_id} className="text-sm">
              <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
                <Link to={`/recordings/${l.recording_id}`} className="font-semibold text-ink hover:text-accent">
                  {formatShortDate(l.date)} · {l.title || "Lecture"}
                </Link>
                <EmphasisDots level={l.emphasis} />
                {l.exam && <span className="rounded-full bg-danger/10 px-2 py-0.5 text-[11px] font-semibold text-danger">On a test</span>}
              </div>
              {l.why && <p className="text-xs text-ink/55">{l.why[0].toUpperCase() + l.why.slice(1)}</p>}
              {l.moments.length > 0 && (
                <div className="mt-1 flex flex-wrap gap-1.5">
                  {l.moments.map((m) => (
                    <Link
                      key={m.t}
                      to={`/recordings/${l.recording_id}?t=${Math.round(m.t)}`}
                      className="inline-flex max-w-full items-center gap-1.5 rounded-full border border-line bg-wash/60 px-2.5 py-1 text-xs text-ink/70 transition hover:border-accent/40 hover:text-accent"
                    >
                      <span className="font-semibold tabular-nums">{formatTimestamp(m.t)}</span>
                      {m.note && <span className="truncate">{m.note}</span>}
                    </Link>
                  ))}
                </div>
              )}
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}

// The class page's Topics tab: browse lectures by concept, the professor's emphasis
// meter, the concept map, and tagging and Obsidian export.
export default function ClassTopics({ klass }) {
  const [data, setData] = useState(null);
  const [settings, setSettings] = useState(null);
  const [view, setView] = useState("list");
  const [sort, setSort] = useState("emphasis");
  const [query, setQuery] = useState("");
  const [open, setOpen] = useState(null);
  const [selected, setSelected] = useState(null);
  const [withLectures, setWithLectures] = useState(false);
  const [tagging, setTagging] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  const load = useCallback(() => api.get(`/classes/${klass.id}/topics`).then((r) => setData(r.data)).catch(() => setData(null)), [klass.id]);
  useEffect(() => { load(); }, [load]);
  useEffect(() => { api.get("/claude/settings").then((r) => setSettings(r.data)).catch(() => {}); }, []);
  useEffect(() => {
    if (!data?.queued) return undefined;
    const t = setInterval(async () => {
      const r = await api.post(`/classes/${klass.id}/topics/check`).catch(() => null);
      if (r) setData(r.data);
    }, 30000);
    return () => clearInterval(t);
  }, [data?.queued, klass.id]);

  const start = async (model, mode, retag) => {
    setBusy(true);
    setError(null);
    try {
      const r = await api.post(`/classes/${klass.id}/topics`, { model, mode, retag });
      setData(r.data);
      setTagging(false);
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't start tagging.");
    } finally {
      setBusy(false);
    }
  };

  const shown = useMemo(() => (data ? sortTopics(filterTopics(data.topics, query), sort) : []), [data, query, sort]);
  if (!data) return <p className="text-sm text-ink/50">Loading…</p>;

  const topics = data.topics;
  const selectedTopic = topics.find((t) => t.id === selected);
  const color = klass.color || "rgb(var(--accent))";
  const tagged = data.transcribed - data.untagged - data.queued;

  return (
    <div className="space-y-4">
      <div className="card p-6">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h2 className="flex items-center gap-2 font-display text-xl text-ink"><Tags size={17} /> Topics</h2>
            <p className="text-sm text-ink/55">
              {topics.length
                ? `${topics.length} topics from ${tagged} lecture${tagged === 1 ? "" : "s"}, ranked by how much the professor stressed them.`
                : data.transcribed
                  ? "Have Claude tag your lectures to browse this class by concept and see what was stressed most."
                  : "Once lectures are transcribed, Claude can tag them with the concepts they taught."}
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            {data.transcribed > 0 && !data.queued && (
              <button className={data.untagged ? "btn-primary" : "btn-ghost"} onClick={() => setTagging((v) => !v)}>
                <Tags size={15} /> {data.untagged ? `Tag ${data.untagged} lecture${data.untagged === 1 ? "" : "s"}` : "Tag again"}
              </button>
            )}
            {topics.length > 0 && (
              <a className="btn-ghost" href={`/api/classes/${klass.id}/obsidian.zip`} title="Download linked Markdown notes for Obsidian: one per lecture and one per topic">
                <Download size={15} /> Obsidian
              </a>
            )}
          </div>
        </div>
        {data.queued > 0 && (
          <p className="mt-3 flex items-center gap-2 text-sm text-ink/65">
            <Loader2 size={15} className="animate-spin text-accent" />
            Claude is tagging {data.queued} lecture{data.queued === 1 ? "" : "s"}. Batches usually take a few minutes; you can leave this page.
          </p>
        )}
        {tagging && (
          <div className="mt-4 border-t border-line/70 pt-4">
            {data.untagged > 0 ? (
              <TagTopicsPanel settings={settings} estimate={data.estimate_new} onStart={(m, md) => start(m, md, false)} busy={busy}
                label={`Tag ${data.untagged} new lecture${data.untagged === 1 ? "" : "s"}`} />
            ) : (
              <TagTopicsPanel settings={settings} estimate={data.estimate_all} onStart={(m, md) => start(m, md, true)} busy={busy}
                label={`Tag all ${data.estimate_all.count} again`} />
            )}
            <p className="mt-2 text-xs text-ink/50">
              Topics keep their names from lecture to lecture, so later lectures add to the same topics.
              {settings?.auto_topics ? " New summaries tag their lecture's topics automatically." : ""}
            </p>
          </div>
        )}
        {data.error && !data.queued && <p className="alert-error mt-3">{data.error}</p>}
        {error && <p className="alert-error mt-3">{error}</p>}
      </div>

      {topics.length > 0 && (
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="segmented text-sm">
            <button aria-pressed={view === "list"} onClick={() => setView("list")}><List size={14} /> By topic</button>
            <button aria-pressed={view === "map"} onClick={() => setView("map")}><Network size={14} /> Concept map</button>
          </div>
          {view === "list" ? (
            <div className="flex flex-wrap items-center gap-2">
              <label className="relative">
                <Search size={14} className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-ink/40" />
                <input className="input !w-48 !py-1.5 !pl-8 text-sm" placeholder="Find a topic" value={query} onChange={(e) => setQuery(e.target.value)} />
              </label>
              <select className="input !w-auto !py-1.5 text-sm" value={sort} onChange={(e) => setSort(e.target.value)} aria-label="Sort topics">
                <option value="emphasis">Most stressed</option>
                <option value="first">Order taught</option>
                <option value="az">A to Z</option>
              </select>
            </div>
          ) : (
            <label className="flex items-center gap-2 text-sm text-ink/70">
              <input type="checkbox" checked={withLectures} onChange={(e) => setWithLectures(e.target.checked)} /> Show lectures
            </label>
          )}
        </div>
      )}

      {topics.length > 0 && view === "list" && (
        <div className="card divide-y divide-line/70 p-2">
          <div className="flex items-center gap-2 px-3 pb-2 pt-2 text-xs text-ink/50">
            <Gauge size={14} /> Emphasis meter: how strongly and how long the professor covered each topic, across every lecture.
          </div>
          {shown.map((t) => {
            const isOpen = open === t.id;
            return (
              <div key={t.id}>
                <button
                  className="flex w-full flex-wrap items-center gap-x-4 gap-y-1 rounded-lg px-3 py-3 text-left transition hover:bg-wash/70"
                  onClick={() => setOpen(isOpen ? null : t.id)}
                  aria-expanded={isOpen}
                >
                  <span className="min-w-0 flex-1">
                    <span className="font-semibold text-ink">{t.name}</span>
                    {t.exam && <span className="ml-2 rounded-full bg-danger/10 px-2 py-0.5 text-[11px] font-semibold text-danger">On a test</span>}
                    <span className="block truncate text-xs text-ink/50">
                      {t.lectures.length} lecture{t.lectures.length === 1 ? "" : "s"} · about {Math.max(1, Math.round(t.minutes))} min
                      {t.description ? ` · ${t.description}` : ""}
                    </span>
                  </span>
                  <span className="w-24 text-right text-xs font-semibold text-ink/55">{levelLabel(t.level)}</span>
                  <Meter level={t.level} color={color} />
                  <ChevronDown size={16} className={`text-ink/40 transition ${isOpen ? "rotate-180" : ""}`} />
                </button>
                {isOpen && (
                  <div className="px-3 pb-4 pt-1">
                    <TopicDetail topic={t} overview={data} onSelect={(id) => { setOpen(id); setQuery(""); }} onRenamed={(id) => { load(); setOpen(id); }} />
                  </div>
                )}
              </div>
            );
          })}
          {!shown.length && <p className="px-3 py-6 text-center text-sm text-ink/50">No topics match “{query}”.</p>}
        </div>
      )}

      {topics.length > 0 && view === "map" && (
        <div className="grid gap-4 lg:grid-cols-[minmax(0,1fr)_20rem]">
          <ConceptMap overview={data} color={color} selected={selected} onSelect={setSelected} withLectures={withLectures} seed={klass.id} />
          <div className="card max-h-[min(70vh,620px)] overflow-y-auto p-5">
            {selectedTopic ? (
              <>
                <button className="icon-btn float-right -mr-2 -mt-2 !h-8 !w-8" onClick={() => setSelected(null)} aria-label="Close"><X size={15} /></button>
                <TopicDetail topic={selectedTopic} overview={data} onSelect={setSelected} onRenamed={(id) => { load(); setSelected(id); }} />
              </>
            ) : (
              <div className="space-y-3 text-sm text-ink/60">
                <p className="font-semibold text-ink">Click a topic to see where it was taught.</p>
                <p>Lines are connections a lecture made between two topics. Drag to move the map or a dot, and scroll to zoom.</p>
                <p className="text-xs text-ink/45">
                  Want this in Obsidian? <a className="font-semibold text-accent underline" href={`/api/classes/${klass.id}/obsidian.zip`}>Download the notes</a> and
                  open the folder as a vault; its graph view shows the same web.
                </p>
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
