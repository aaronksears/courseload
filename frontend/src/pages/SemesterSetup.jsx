import { useEffect, useMemo, useState } from "react";
import { useNavigate } from "react-router-dom";
import { ArrowLeft, ArrowRight, Check, Plus, Trash2, ChevronDown, Link2, Palette, Sparkles, Loader2, CircleAlert } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import { useTerms } from "../lib/terms";
import { CLASS_COLOR_PALETTE } from "../lib/constants";
import { siteHref } from "../lib/links";
import { allPalettes, useAppearance } from "../lib/theme";
import { KINDS } from "../components/SchoolSync";
import PageHeader from "../components/PageHeader";

const SEASONS = ["Winter", "Spring", "Summer", "Fall"];
const DAY_OPTIONS = ["M", "Tu", "W", "Th", "F", "Sa", "Su"];
const STEPS = [
  { id: "term", label: "Semester" },
  { id: "classes", label: "Classes" },
  { id: "feeds", label: "Course feeds" },
  { id: "look", label: "Look and finish" },
];

const prettyDay = (iso) => new Date(`${iso}T00:00:00`).toLocaleDateString(undefined, { weekday: "short", month: "short", day: "numeric" });

// The term you're most likely setting up: the next one to start.
function suggestTerm(now = new Date()) {
  const m = now.getMonth() + 1;
  const y = now.getFullYear();
  if (m >= 11) return { season: "Winter", year: y + 1 };
  if (m <= 2) return { season: "Winter", year: y };
  if (m <= 4) return { season: "Spring", year: y };
  if (m <= 6) return { season: "Summer", year: y };
  return { season: "Fall", year: y };
}

let nextKey = 1;
const newClass = (i) => ({
  key: nextKey++,
  name: "",
  class_number: "",
  color: CLASS_COLOR_PALETTE[i % CLASS_COLOR_PALETTE.length],
  meeting_days: [],
  start_time: "",
  end_time: "",
  professor: "",
  location: "",
  room: "",
  site_url: "",
  ls_feed: "",
  open: false,
});

function StepDots({ step, setStep, canGo }) {
  return (
    <ol className="flex flex-wrap items-center gap-2">
      {STEPS.map((s, i) => (
        <li key={s.id} className="flex items-center gap-2">
          {i > 0 && <span className="h-px w-6 bg-line" />}
          <button
            type="button"
            disabled={!canGo(i)}
            onClick={() => setStep(i)}
            className={`inline-flex items-center gap-2 rounded-full px-3 py-1.5 text-xs font-semibold transition disabled:cursor-not-allowed ${
              i === step ? "bg-ink text-paper" : i < step ? "bg-accent/15 text-accent" : "text-ink/50"
            }`}
          >
            <span className={`flex h-5 w-5 items-center justify-center rounded-full text-[11px] ${i === step ? "bg-paper/20" : i < step ? "bg-accent text-accent-ink" : "border border-line"}`}>
              {i < step ? <Check size={11} strokeWidth={3} /> : i + 1}
            </span>
            {s.label}
          </button>
        </li>
      ))}
    </ol>
  );
}

function ClassCard({ c, index, onChange, onRemove, canRemove }) {
  const set = (key) => (e) => onChange({ [key]: e.target.value });
  const toggleDay = (d) => onChange({ meeting_days: c.meeting_days.includes(d) ? c.meeting_days.filter((x) => x !== d) : [...c.meeting_days, d] });
  return (
    <div className="card relative overflow-hidden p-4 sm:p-5">
      <span className="absolute inset-y-0 left-0 w-1.5" style={{ backgroundColor: c.color }} />
      <div className="grid gap-3 sm:grid-cols-[1fr_10rem]">
        <div>
          <label className="label">Class {index + 1}</label>
          <input className="input" value={c.name} onChange={set("name")} placeholder="Organic Chemistry II" autoFocus={index > 0 && !c.name} />
        </div>
        <div>
          <label className="label">Number</label>
          <input className="input" value={c.class_number} onChange={set("class_number")} placeholder="CHEM 352" />
        </div>
      </div>

      <div className="mt-3 flex flex-wrap items-end gap-x-5 gap-y-3">
        <div>
          <span className="label">Meets</span>
          <div className="flex gap-1">
            {DAY_OPTIONS.map((d) => (
              <button
                type="button"
                key={d}
                aria-pressed={c.meeting_days.includes(d)}
                onClick={() => toggleDay(d)}
                className={`h-8 w-8 rounded-full text-[11px] font-semibold transition ${
                  c.meeting_days.includes(d) ? "bg-accent text-accent-ink" : "border border-line bg-surface text-ink/60 hover:text-ink"
                }`}
              >
                {d}
              </button>
            ))}
          </div>
        </div>
        <div className="flex items-end gap-2">
          <div>
            <label className="label">From</label>
            <input type="time" className="input !w-32" value={c.start_time} onChange={set("start_time")} />
          </div>
          <div>
            <label className="label">To</label>
            <input type="time" className="input !w-32" value={c.end_time} onChange={set("end_time")} />
          </div>
        </div>
        <div>
          <span className="label">Color</span>
          <div className="flex flex-wrap gap-1.5">
            {CLASS_COLOR_PALETTE.map((col) => (
              <button
                type="button"
                key={col}
                aria-label={`Color ${col}`}
                aria-pressed={c.color === col}
                onClick={() => onChange({ color: col })}
                className="h-6 w-6 rounded-full transition hover:scale-110"
                style={{ backgroundColor: col, boxShadow: c.color === col ? `0 0 0 2px rgb(var(--surface)), 0 0 0 4px ${col}` : "none" }}
              />
            ))}
            <label
              title="Pick any color"
              className="relative h-6 w-6 cursor-pointer rounded-full border-2 border-dashed border-ink/30"
              style={!CLASS_COLOR_PALETTE.includes(c.color) ? { backgroundColor: c.color, borderStyle: "solid", borderColor: "transparent", boxShadow: `0 0 0 2px rgb(var(--surface)), 0 0 0 4px ${c.color}` } : undefined}
            >
              <input type="color" aria-label="Custom color" value={/^#[0-9a-f]{6}$/i.test(c.color) ? c.color : "#888888"} onChange={(e) => onChange({ color: e.target.value.toUpperCase() })} className="absolute inset-0 cursor-pointer opacity-0" />
            </label>
          </div>
        </div>
      </div>

      <div className="mt-3 flex items-center justify-between">
        <button type="button" onClick={() => onChange({ open: !c.open })} className="inline-flex items-center gap-1 text-xs font-semibold text-ink/60 hover:text-ink">
          <ChevronDown size={14} className={`transition ${c.open ? "rotate-180" : ""}`} /> {c.open ? "Fewer details" : "Professor, room, course site"}
        </button>
        {canRemove && (
          <button type="button" onClick={onRemove} className="inline-flex items-center gap-1 text-xs font-semibold text-ink/50 hover:text-danger">
            <Trash2 size={13} /> Remove
          </button>
        )}
      </div>
      {c.open && (
        <div className="mt-3 grid gap-3 sm:grid-cols-3">
          <div>
            <label className="label">Professor</label>
            <input className="input" value={c.professor} onChange={set("professor")} placeholder="Dr. Alvarez" />
          </div>
          <div>
            <label className="label">Building</label>
            <input className="input" value={c.location} onChange={set("location")} placeholder="Eyring Science Center" />
          </div>
          <div>
            <label className="label">Room</label>
            <input className="input" value={c.room} onChange={set("room")} placeholder="C215" />
          </div>
          <div className="sm:col-span-3">
            <label className="label">Course site</label>
            <input className="input" inputMode="url" value={c.site_url} onChange={set("site_url")} placeholder="https://canvas.school.edu/courses/1234" />
          </div>
        </div>
      )}
    </div>
  );
}

export default function SemesterSetup() {
  const navigate = useNavigate();
  const { allClasses, terms, createClass, archiveSemester, loadAll, setSemesterFilter, saveTerm } = useData();
  const termDates = useTerms();
  const { prefs, update } = useAppearance();
  const suggested = suggestTerm();
  const [step, setStep] = useState(0);
  const [season, setSeason] = useState(suggested.season);
  const [year, setYear] = useState(String(suggested.year));
  const [archive, setArchive] = useState(true);
  const [classes, setClasses] = useState([newClass(0)]);
  const [canvasFeed, setCanvasFeed] = useState("");
  const [sources, setSources] = useState([]);
  const [run, setRun] = useState(null); // { steps: [{label, state, detail}], done }
  const [dates, setDates] = useState({ start_date: "", end_date: "" });

  // Fill in the dates already saved for this term, if any.
  const savedTerm = (termDates || []).find((t) => t.name === `${season} ${year}`.trim());
  useEffect(() => {
    setDates({ start_date: savedTerm?.start_date || "", end_date: savedTerm?.end_date || "" });
  }, [savedTerm?.name, savedTerm?.start_date, savedTerm?.end_date]);

  const term = `${season} ${year}`.trim();
  const oldTerms = useMemo(
    () => [...new Set(allClasses.filter((c) => !c.archived && c.term !== term).map((c) => c.term || ""))],
    [allClasses, term]
  );
  const oldCount = allClasses.filter((c) => !c.archived && c.term !== term).length;
  const hasCanvasFeed = sources.some((s) => s.kind === "canvas_feed");
  const named = classes.filter((c) => c.name.trim());

  useEffect(() => {
    api.get("/sync/sources").then((r) => setSources(r.data)).catch(() => {});
  }, []);

  const canGo = (i) => i <= 1 || named.length > 0;
  const patch = (key, p) => setClasses((list) => list.map((c) => (c.key === key ? { ...c, ...p } : c)));

  const finish = async () => {
    const steps = [];
    // Each step shows "Adding…" while it runs and "Added…" once it's done.
    const push = (label, doneLabel) => {
      steps.push({ label, doneLabel, state: "working", detail: "" });
      setRun({ steps: [...steps], done: false });
      return steps.length - 1;
    };
    const settle = (i, state, detail = "") => {
      steps[i] = { ...steps[i], state, detail, label: state === "ok" ? steps[i].doneLabel : steps[i].label };
      setRun({ steps: [...steps], done: false });
    };

    if (archive && oldCount) {
      const i = push(
        `Archiving ${oldCount} ${oldCount === 1 ? "class" : "classes"} from last semester`,
        `Archived ${oldCount} ${oldCount === 1 ? "class" : "classes"} from last semester`
      );
      try {
        for (const t of oldTerms) await archiveSemester(t, true);
        settle(i, "ok");
      } catch {
        settle(i, "error", "Some couldn't be archived. You can archive them from the semester menu.");
      }
    }

    const created = {};
    const i = push(
      `Adding ${named.length} ${named.length === 1 ? "class" : "classes"} for ${term}`,
      `Added ${named.length} ${named.length === 1 ? "class" : "classes"} for ${term}`
    );
    const failed = [];
    for (const c of named) {
      try {
        const site = c.site_url.trim() ? siteHref(c.site_url.trim()) || "" : "";
        const res = await createClass({
          name: c.name.trim(),
          class_number: c.class_number.trim(),
          color: c.color,
          meeting_days: DAY_OPTIONS.filter((d) => c.meeting_days.includes(d)).join(","),
          start_time: c.start_time,
          end_time: c.end_time,
          professor: c.professor.trim(),
          location: c.location.trim(),
          room: c.room.trim(),
          site_url: site,
          term,
        });
        created[c.key] = res;
      } catch {
        failed.push(c.name);
      }
    }
    settle(i, failed.length ? "error" : "ok", failed.length ? `Couldn't add ${failed.join(", ")}.` : "");

    const datesChanged = dates.start_date !== (savedTerm?.start_date || "") || dates.end_date !== (savedTerm?.end_date || "");
    if ((dates.start_date || dates.end_date) && datesChanged) {
      const k = push(`Saving the dates for ${term}`, `Saved the dates for ${term}`);
      try {
        await saveTerm(term, { start_date: dates.start_date || null, end_date: dates.end_date || null });
        settle(k, "ok", "");
      } catch (err) {
        const d = err?.response?.data?.detail;
        settle(k, "error", (typeof d === "string" && d) || "Couldn't save them. You can add them from the dashboard.");
      }
    }

    const feeds = [];
    if (canvasFeed.trim()) feeds.push({ kind: "canvas_feed", url: canvasFeed.trim(), label: `Canvas ${term}` });
    for (const c of named) {
      if (c.ls_feed.trim() && created[c.key]) feeds.push({ kind: "learning_suite_feed", url: c.ls_feed.trim(), class_id: created[c.key].id, label: c.name.trim() });
    }
    for (const f of feeds) {
      const what = f.kind === "canvas_feed" ? "your Canvas feed" : `Learning Suite for ${f.label}`;
      const j = push(`Connecting ${what}`, `Connected ${what}`);
      try {
        const res = await api.post("/sync/sources", { token: "", ...f });
        const r = res.data.result;
        settle(j, r.ok ? "ok" : "error", r.ok ? `${r.added} assignments brought in.` : r.error);
      } catch (err) {
        settle(j, "error", err?.response?.data?.detail || "That link didn't work. You can fix it in Settings.");
      }
    }

    await loadAll();
    setSemesterFilter("current");
    setRun({ steps: [...steps], done: true });
  };

  if (run) {
    const problems = run.steps.some((s) => s.state === "error");
    return (
      <div className="page page-narrow space-y-6 py-8">
        <div className="card p-6">
          <p className="eyebrow">{term}</p>
          <h1 className="page-title">{run.done ? (problems ? "Almost there" : "You're all set") : "Setting things up"}</h1>
          <ul className="mt-6 space-y-3">
            {run.steps.map((s, i) => (
              <li key={i} className="flex items-start gap-3">
                <span className="mt-0.5 flex h-6 w-6 flex-shrink-0 items-center justify-center rounded-full bg-wash">
                  {s.state === "working" ? (
                    <Loader2 size={14} className="animate-spin text-ink/60" />
                  ) : s.state === "ok" ? (
                    <Check size={14} strokeWidth={3} className="text-success" />
                  ) : (
                    <CircleAlert size={14} className="text-danger" />
                  )}
                </span>
                <span>
                  <span className="block text-sm font-semibold text-ink">{s.label}</span>
                  {s.detail && <span className={`block text-xs ${s.state === "error" ? "text-danger" : "text-ink/60"}`}>{s.detail}</span>}
                </span>
              </li>
            ))}
          </ul>
          {run.done && (
            <div className="mt-8 flex flex-wrap gap-2">
              <button className="btn-primary" onClick={() => navigate("/")}>
                Go to the dashboard <ArrowRight size={16} />
              </button>
              {problems && (
                <button className="btn-ghost" onClick={() => navigate("/settings")}>
                  Open Settings
                </button>
              )}
            </div>
          )}
        </div>
      </div>
    );
  }

  return (
    <div className="page page-narrow space-y-6 py-8">
      <div>
        <PageHeader eyebrow="New semester" title={`Set up ${term || "your semester"}`} />
        <p className="mt-3 text-sm text-ink/60">Classes, course links, feeds and colors in one go. You can change any of it later.</p>
      </div>

      <StepDots step={step} setStep={setStep} canGo={canGo} />

      {step === 0 && (
        <div className="card space-y-5 p-6">
          <div>
            <span className="label">Which semester?</span>
            <div className="flex flex-wrap items-center gap-2">
              <div className="segmented">
                {SEASONS.map((s) => (
                  <button key={s} type="button" aria-pressed={season === s} onClick={() => setSeason(s)}>
                    {s}
                  </button>
                ))}
              </div>
              <input className="input !w-28" inputMode="numeric" value={year} onChange={(e) => setYear(e.target.value.replace(/\D/g, "").slice(0, 4))} aria-label="Year" />
            </div>
            {terms.includes(term) && <p className="mt-2 text-xs text-ink/60">You already have classes in {term}. New ones will join them.</p>}
          </div>
          <div className="grid gap-3 sm:grid-cols-2">
            <label><span className="label">First day of class <span className="font-normal text-ink/50">(optional)</span></span>
              <input type="date" className="input" value={dates.start_date} onChange={(e) => setDates((d) => ({ ...d, start_date: e.target.value }))} />
            </label>
            <label><span className="label">Last day of class</span>
              <input type="date" className="input" value={dates.end_date} min={dates.start_date || undefined} onChange={(e) => setDates((d) => ({ ...d, end_date: e.target.value }))} />
            </label>
            <p className="text-xs text-ink/55 sm:col-span-2">
              These show what week it is on your dashboard and list each class's lectures. Add finals and days off later from the dashboard.
            </p>
          </div>
          {oldCount > 0 && (
            <label className="flex cursor-pointer items-start gap-3 rounded-2xl border border-line bg-wash/40 p-4">
              <input type="checkbox" className="mt-0.5 h-4 w-4 accent-[rgb(var(--accent))]" checked={archive} onChange={(e) => setArchive(e.target.checked)} />
              <span>
                <span className="block text-sm font-semibold text-ink">
                  Archive last semester's {oldCount} {oldCount === 1 ? "class" : "classes"}
                </span>
                <span className="block text-xs text-ink/60">
                  {oldTerms.filter(Boolean).join(", ") || "Classes without a term"} will move to Archived, out of your planners. Nothing is deleted.
                </span>
              </span>
            </label>
          )}
        </div>
      )}

      {step === 1 && (
        <div className="space-y-3">
          {classes.map((c, i) => (
            <ClassCard
              key={c.key}
              c={c}
              index={i}
              onChange={(p) => patch(c.key, p)}
              onRemove={() => setClasses((list) => list.filter((x) => x.key !== c.key))}
              canRemove={classes.length > 1}
            />
          ))}
          <button type="button" className="btn-ghost w-full border-dashed" onClick={() => setClasses((list) => [...list, newClass(list.length)])}>
            <Plus size={16} /> Add another class
          </button>
          <p className="text-center text-xs text-ink/55">Tip: include the class number. Canvas matches its courses to your classes by name or number.</p>
        </div>
      )}

      {step === 2 && (
        <div className="space-y-4">
          <div className="card p-6">
            <h2 className="flex items-center gap-2 font-display text-xl text-ink">
              <Link2 size={17} /> Canvas
            </h2>
            {hasCanvasFeed ? (
              <p className="mt-2 text-sm text-ink/65">
                Your Canvas feed is already connected. It covers every course, so it will bring in {term} assignments on its own.
              </p>
            ) : (
              <>
                <p className="mb-3 mt-1 text-sm text-ink/60">{KINDS.canvas_feed.help}</p>
                <input className="input" value={canvasFeed} onChange={(e) => setCanvasFeed(e.target.value)} placeholder={KINDS.canvas_feed.placeholder} />
              </>
            )}
          </div>
          <div className="card p-6">
            <h2 className="flex items-center gap-2 font-display text-xl text-ink">
              <Link2 size={17} /> Learning Suite
            </h2>
            <p className="mb-4 mt-1 text-sm text-ink/60">{KINDS.learning_suite_feed.help} Leave any class empty if it doesn't use Learning Suite.</p>
            <div className="space-y-3">
              {named.map((c) => (
                <div key={c.key} className="grid items-center gap-2 sm:grid-cols-[12rem_1fr]">
                  <span className="flex items-center gap-2 truncate text-sm font-semibold text-ink">
                    <span className="h-2.5 w-2.5 flex-shrink-0 rounded-full" style={{ backgroundColor: c.color }} /> {c.name}
                  </span>
                  <input className="input" value={c.ls_feed} onChange={(e) => patch(c.key, { ls_feed: e.target.value })} placeholder={KINDS.learning_suite_feed.placeholder} />
                </div>
              ))}
            </div>
          </div>
          <p className="text-center text-xs text-ink/55">Feeds are optional. You can add them later in Settings.</p>
        </div>
      )}

      {step === 3 && (
        <div className="space-y-4">
          <div className="card p-6">
            <h2 className="flex items-center gap-2 font-display text-xl text-ink">
              <Palette size={17} /> A fresh look for a fresh semester?
            </h2>
            <p className="mb-4 mt-1 text-sm text-ink/60">Optional. Fonts and your own palettes are in Settings.</p>
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
              {allPalettes(prefs).map((p) => (
                <button
                  key={p.id}
                  type="button"
                  aria-pressed={prefs.theme === p.id}
                  onClick={() => update({ theme: p.id })}
                  className={`rounded-2xl border p-3 text-left transition ${prefs.theme === p.id ? "border-accent bg-accent/10" : "border-line hover:border-ink/30"}`}
                >
                  <span className="mb-2 flex h-8 overflow-hidden rounded-lg">
                    {["paper", "surface", "accent", "bloom", "ink"].map((k) => (
                      <span key={k} className="flex-1" style={{ backgroundColor: p.colors[k] }} />
                    ))}
                  </span>
                  <span className="block truncate text-xs font-semibold text-ink">{p.name}</span>
                </button>
              ))}
            </div>
          </div>
          <div className="card p-6">
            <h2 className="font-display text-xl text-ink">Ready to go</h2>
            <ul className="mt-3 space-y-2 text-sm text-ink/75">
              {archive && oldCount > 0 && <li>Archive {oldCount} {oldCount === 1 ? "class" : "classes"} from last semester</li>}
              <li>
                Add {named.length} {named.length === 1 ? "class" : "classes"} for {term}:{" "}
                {named.map((c, i) => (
                  <span key={c.key} className="inline-flex items-center gap-1 font-semibold text-ink">
                    <span className="h-2 w-2 rounded-full" style={{ backgroundColor: c.color }} />
                    {c.name}
                    {i < named.length - 1 ? ", " : ""}
                  </span>
                ))}
              </li>
              {dates.start_date && dates.end_date && <li>Set {term} to run {prettyDay(dates.start_date)} to {prettyDay(dates.end_date)}</li>}
              {canvasFeed.trim() && <li>Connect your Canvas feed</li>}
              {named.filter((c) => c.ls_feed.trim()).length > 0 && <li>Connect {named.filter((c) => c.ls_feed.trim()).length} Learning Suite feeds</li>}
            </ul>
          </div>
        </div>
      )}

      <div className="flex items-center justify-between">
        <button type="button" className="btn-ghost" onClick={() => (step ? setStep(step - 1) : navigate(-1))}>
          <ArrowLeft size={16} /> {step ? "Back" : "Cancel"}
        </button>
        {step < STEPS.length - 1 ? (
          <button
            type="button"
            className="btn-primary"
            disabled={(step === 0 && !/^\d{4}$/.test(year)) || (step === 1 && named.length === 0)}
            onClick={() => setStep(step + 1)}
          >
            Next <ArrowRight size={16} />
          </button>
        ) : (
          <button type="button" className="btn-primary" onClick={finish}>
            <Sparkles size={16} /> Set up {term}
          </button>
        )}
      </div>
    </div>
  );
}
