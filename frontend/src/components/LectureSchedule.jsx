import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import { CalendarRange, Check, Mic, NotebookPen, Signature, Upload } from "lucide-react";
import api from "../lib/api";
import { inMacApp } from "../lib/macApp";
import { lectureSchedule } from "../lib/lectures";
import { lectureUrl, useTerms } from "../lib/terms";
import { formatShortDate } from "../lib/recordingDates";
import { formatTime } from "../lib/dates";
import { formatDuration, localISODate } from "../lib/recordings";
import { openLectureNote } from "../lib/noteApi";
import { firstLine } from "../lib/handwriting";
import { StatusPill } from "./RecordingList";
import UploadRecording from "./UploadRecording";
import TermEditor from "./TermEditor";

// Every meeting of a class this term, with its recording and your notes, or a way to add them.
// `notes` is the class's notes, or null while they load.
export default function LectureSchedule({ klass, notes, drawings = [], reloadKey = 0, onUploaded, onError, actions = null }) {
  const navigate = useNavigate();
  const terms = useTerms();
  const term = terms === null ? undefined : terms.find((t) => t.name === klass.term) || null;
  const [recs, setRecs] = useState(null);
  const [upload, setUpload] = useState(null); // { date, title }
  const [editTerm, setEditTerm] = useState(false);
  const listRef = useRef(null);
  const today = localISODate(new Date());
  const mac = inMacApp();

  useEffect(() => {
    api.get("/recordings", { params: { class_id: klass.id } }).then((r) => setRecs(r.data)).catch(() => setRecs([]));
  }, [klass.id, reloadKey]);

  const rows = useMemo(() => (term !== undefined && recs ? lectureSchedule(klass, term, recs, today, notes || [], drawings) : null), [klass, term, recs, today, notes, drawings]);
  const scheduled = (rows || []).filter((r) => r.number);
  const past = scheduled.filter((r) => r.date <= today);
  const recorded = past.filter((r) => r.state === "recorded").length;
  const noted = scheduled.filter((r) => r.note?.written || r.drawn).length;
  const write = (date) => openLectureNote(klass.id, date).then((n) => navigate(`/notes/${n.id}`)).catch(() => onError?.("Couldn't open that note. Check your connection."));
  const titleFor = (row) => `Lecture ${row.number}`;

  const jumpToToday = () => listRef.current?.querySelector("[data-now]")?.scrollIntoView({ behavior: "smooth", block: "center" });

  if (rows === null) return <p className="text-sm text-quiet">Loading…</p>;

  const noDates = !term?.start_date || !term?.end_date;
  const nowIndex = rows.findIndex((r) => r.date >= today);

  return (
    <div className="card p-6">
      <div className="mb-3 flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="flex items-center gap-2 font-display text-xl text-ink"><CalendarRange size={17} /> Lectures</h2>
          <p className="text-sm text-quiet">
            {scheduled.length > 0 ? `${recorded} of ${past.length} so far recorded · ${noted} with notes · ${scheduled.length} this term. ` : ""}
            {nowIndex > 3 && (
              <button type="button" className="font-semibold text-accent hover:underline" onClick={jumpToToday}>Jump to today</button>
            )}
          </p>
        </div>
        {actions}
      </div>

      {noDates ? (
        <p className="text-sm text-quiet">
          {klass.term ? (
            <><button type="button" className="font-semibold text-accent underline" onClick={() => setEditTerm(true)}>Add the first and last day of class</button>{" "}
              for <b>{klass.term}</b> to list every lecture here.
              <TermEditor open={editTerm} name={klass.term} onClose={() => setEditTerm(false)} /></>
          ) : (
            <>Give this class a term (Edit) and set that term's dates in{" "}
              <Link to="/settings#terms" className="font-semibold text-accent underline">Settings → Semesters</Link> to list every lecture here.</>
          )}
        </p>
      ) : !klass.meeting_days ? (
        <p className="text-sm text-quiet">Add this class's meeting days (Edit) to list its lectures.</p>
      ) : null}

      {rows.length > 0 && (
        <ul ref={listRef} className="divide-y divide-line/70">
          {rows.map((row, i) => {
            // A day can have more than one recording (a review session, a test).
            const dayRecs = [...row.recordings].sort((a, b) => (b.duration_sec || 0) - (a.duration_sec || 0));
            const open = dayRecs[0] ? `/recordings/${dayRecs[0].id}` : lectureUrl(klass.id, row.date);
            const written = row.note?.written;
            const offer = notes && !written && !row.drawn && (row.date <= today || i === nowIndex);
            const stop = (e) => e.stopPropagation();
            const addNotes = (show) => (
              <button type="button" className={`min-h-[1.75rem] items-center gap-1.5 text-sm font-semibold text-quiet hover:text-accent ${show}`} onClick={(e) => { stop(e); write(row.date); }}>
                <NotebookPen size={14} /> Add notes
              </button>
            );
            return (
              <li
                key={row.date}
                {...(i === nowIndex ? { "data-now": "" } : {})}
                onClick={() => navigate(open)}
                className={`-mx-3 flex min-h-[3.25rem] flex-col gap-x-3 rounded-lg px-3 py-2.5 row-link sm:flex-row ${row.state === "today" ? "bg-accent/10" : ""}`}
              >
                <span className={`flex-shrink-0 text-xs font-semibold tabular-nums text-quiet sm:w-24 sm:pt-0.5 sm:text-sm sm:text-ink ${row.state === "upcoming" ? "sm:text-ink/60" : ""}`}>{formatShortDate(row.date)}</span>
                <span className="min-w-0 flex-1 space-y-1">
                  {(dayRecs.length ? dayRecs : [null]).map((rec, j) => (
                    <span key={rec?.id || "none"} className="flex min-h-[1.5rem] items-center gap-3">
                      <span className="min-w-0 flex-1 truncate text-sm">
                        <Link to={rec ? `/recordings/${rec.id}` : open} onClick={stop} className={`font-semibold hover:text-accent ${rec || written || row.drawn ? "text-ink" : row.state === "upcoming" ? "text-quiet" : "text-ink/75"}`}>
                          {rec ? rec.title : row.number ? `Lecture ${row.number}` : "Not on the schedule"}
                        </Link>
                        {!rec && klass.start_time && row.number && <span className="hidden text-quiet sm:inline"> · {formatTime(klass.start_time)}</span>}
                        {rec?.duration_sec > 0 && <span className="text-quiet"> · {formatDuration(rec.duration_sec)}</span>}
                        {rec?.topics?.length > 0 && <span className="text-quiet" title={rec.topics.join(", ")}> · {rec.topics.slice(0, 3).join(", ")}</span>}
                      </span>
                      <span className="flex flex-shrink-0 items-center gap-2" onClick={stop}>
                        {offer && j === 0 && addNotes("mr-3 hidden sm:flex")}
                        {rec && <StatusPill status={rec.status} />}
                        {rec && rec.status === "transcribed" && <Check size={15} className="text-success" />}
                        {row.state === "missed" && <span className="hidden text-xs font-semibold text-quiet sm:inline">Not recorded</span>}
                        {!rec && row.date === today && mac && (
                          <button className="btn-primary !px-3.5 !py-1 text-sm" onClick={() => navigate(`/record?class=${klass.id}&title=${encodeURIComponent(titleFor(row))}`)}>
                            <Mic size={14} /> Record
                          </button>
                        )}
                        {(row.state === "missed" || (row.state === "today" && !mac)) && row.number && (
                          <button className="btn-ghost !px-3.5 !py-1 text-sm" onClick={() => setUpload({ date: row.date, title: titleFor(row) })}>
                            <Upload size={14} /> Upload
                          </button>
                        )}
                      </span>
                    </span>
                  ))}
                  {written && (
                    <Link to={`/notes/${row.note.id}`} onClick={stop} className="group flex min-h-[1.75rem] items-center gap-2 text-sm text-quiet hover:text-ink">
                      <NotebookPen size={14} className="flex-shrink-0 text-accent" />
                      <span className="truncate group-hover:underline">{row.note.preview || "Notes"}</span>
                    </Link>
                  )}
                  {row.drawn && (
                    <Link to={`/handwriting/${row.drawn.id}`} onClick={stop} className="group flex min-h-[1.75rem] items-center gap-2 text-sm text-quiet hover:text-ink">
                      <Signature size={14} className="flex-shrink-0 text-accent" aria-label="Handwriting" />
                      <span className="truncate group-hover:underline">{firstLine(row.drawn)}</span>
                    </Link>
                  )}
                  {offer && addNotes("flex sm:hidden")}
                </span>
              </li>
            );
          })}
        </ul>
      )}

      {rows.length === 0 && !noDates && klass.meeting_days && <p className="text-sm text-quiet">No lectures in this term's dates.</p>}

      <UploadRecording
        open={!!upload}
        onClose={() => setUpload(null)}
        defaultClassId={klass.id}
        defaultDate={upload?.date}
        defaultTitle={upload?.title}
        onDone={(id) => { setUpload(null); onUploaded?.(id); }}
      />
    </div>
  );
}
