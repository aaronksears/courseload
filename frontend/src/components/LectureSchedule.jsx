import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import { CalendarRange, Check, Mic, Upload } from "lucide-react";
import api from "../lib/api";
import { inMacApp } from "../lib/macApp";
import { lectureSchedule } from "../lib/lectures";
import { lectureUrl, useTerms } from "../lib/terms";
import { formatShortDate } from "../lib/recordingDates";
import { formatTime } from "../lib/dates";
import { formatDuration, localISODate } from "../lib/recordings";
import { StatusPill } from "./RecordingList";
import UploadRecording from "./UploadRecording";
import TermEditor from "./TermEditor";

// Every meeting of a class this term, with its recording or a way to add one.
export default function LectureSchedule({ klass, reloadKey = 0, onUploaded, actions = null }) {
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

  const rows = useMemo(() => (term !== undefined && recs ? lectureSchedule(klass, term, recs, today) : null), [klass, term, recs, today]);
  const scheduled = (rows || []).filter((r) => r.number);
  const past = scheduled.filter((r) => r.date <= today);
  const recorded = past.filter((r) => r.state === "recorded").length;
  const titleFor = (row) => `Lecture ${row.number}`;

  const jumpToToday = () => listRef.current?.querySelector("[data-now]")?.scrollIntoView({ behavior: "smooth", block: "center" });

  if (rows === null) return <p className="text-sm text-ink/50">Loading…</p>;

  const noDates = !term?.start_date || !term?.end_date;
  const nowIndex = rows.findIndex((r) => r.date >= today);

  return (
    <div className="card p-6">
      <div className="mb-3 flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="flex items-center gap-2 font-display text-xl text-ink"><CalendarRange size={17} /> Lectures</h2>
          <p className="text-sm text-ink/55">
            {scheduled.length > 0 ? `${recorded} of ${past.length} so far recorded · ${scheduled.length} this term. ` : ""}
            Click a lecture to open it.{" "}
            {nowIndex > 3 && (
              <button type="button" className="font-semibold text-accent hover:underline" onClick={jumpToToday}>Jump to today</button>
            )}
          </p>
        </div>
        {actions}
      </div>

      {noDates ? (
        <p className="text-sm text-ink/65">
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
        <p className="text-sm text-ink/65">Add this class's meeting days (Edit) to list its lectures.</p>
      ) : null}

      {rows.length > 0 && (
        <ul ref={listRef} className="divide-y divide-line/70">
          {rows.flatMap((row, i) => {
            // A day can have more than one recording (a review session, a test): each gets its own line.
            const dayRecs = [...row.recordings].sort((a, b) => (b.duration_sec || 0) - (a.duration_sec || 0));
            const isNow = i === nowIndex;
            return (dayRecs.length ? dayRecs : [null]).map((rec, j) => (
              <li
                key={row.date + (rec?.id || "")}
                {...(isNow && j === 0 ? { "data-now": "" } : {})}
                onClick={() => navigate(rec ? `/recordings/${rec.id}` : lectureUrl(klass.id, row.date))}
                className={`-mx-3 flex min-h-[3.25rem] cursor-pointer flex-wrap items-center gap-x-3 gap-y-1 rounded-lg px-3 py-2 transition hover:bg-wash/70 ${row.state === "upcoming" ? "opacity-60" : ""} ${row.state === "today" ? "bg-accent/10" : ""}`}
              >
                <span className="w-24 flex-shrink-0 text-sm font-semibold tabular-nums text-ink">{j === 0 ? formatShortDate(row.date) : ""}</span>
                <span className="min-w-0 flex-1 truncate text-sm">
                  {rec ? (
                    <Link to={`/recordings/${rec.id}`} className="font-semibold text-ink hover:text-accent">
                      {rec.title}
                    </Link>
                  ) : (
                    <span className="font-semibold text-ink/70">
                      Lecture {row.number}
                      {klass.start_time && <span className="text-ink/45"> · {formatTime(klass.start_time)}</span>}
                    </span>
                  )}
                  {rec?.duration_sec > 0 && <span className="text-ink/45"> · {formatDuration(rec.duration_sec)}</span>}
                  {rec?.topics?.length > 0 && <span className="text-ink/45" title={rec.topics.join(", ")}> · {rec.topics.slice(0, 3).join(", ")}</span>}
                </span>
                <span className="flex flex-shrink-0 items-center gap-2" onClick={(e) => e.stopPropagation()}>
                  {rec && <StatusPill status={rec.status} />}
                  {rec && rec.status === "transcribed" && <Check size={15} className="text-success" />}
                  {row.state === "missed" && <span className="text-xs font-semibold text-ink/45">Not recorded</span>}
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
              </li>
            ));
          })}
        </ul>
      )}

      {rows.length === 0 && !noDates && klass.meeting_days && <p className="text-sm text-ink/55">No lectures in this term's dates.</p>}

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
