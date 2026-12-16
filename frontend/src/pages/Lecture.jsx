import { useEffect, useMemo, useState } from "react";
import { Link, Navigate, useNavigate, useParams } from "react-router-dom";
import { ArrowLeft, Clock, MapPin, Mic, Upload } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import { inMacApp } from "../lib/macApp";
import { lectureDates } from "../lib/lectures";
import { useTerms } from "../lib/terms";
import { formatTime } from "../lib/dates";
import { formatLongDate } from "../lib/recordingDates";
import { localISODate } from "../lib/recordings";
import UploadRecording from "../components/UploadRecording";

// One class meeting. If it has a recording this is that recording's page;
// otherwise it's a page to record or upload it.
export default function Lecture() {
  const { classId, date } = useParams();
  const navigate = useNavigate();
  const { allClasses } = useData();
  const klass = allClasses.find((c) => c.id === classId);
  const terms = useTerms();
  const [recs, setRecs] = useState(null);
  const [uploadOpen, setUploadOpen] = useState(false);
  const today = localISODate(new Date());

  useEffect(() => {
    api.get("/recordings", { params: { class_id: classId, date_from: date, date_to: date } })
      .then((r) => setRecs(r.data)).catch(() => setRecs([]));
  }, [classId, date]);

  const number = useMemo(() => {
    const term = (terms || []).find((t) => t.name === klass?.term);
    return lectureDates(klass, term).find((l) => l.date === date)?.number || null;
  }, [klass, terms, date]);

  if (recs === null || !allClasses.length) return <div className="page py-10 text-sm text-ink/50">Loading…</div>;
  if (recs.length) {
    const best = [...recs].sort((a, b) => (b.duration_sec || 0) - (a.duration_sec || 0))[0];
    return <Navigate to={`/recordings/${best.id}`} replace />;
  }
  if (!klass) return <div className="page py-10 text-sm text-ink/60">Class not found. <Link to="/" className="text-accent underline">Home</Link></div>;

  const title = number ? `Lecture ${number}` : "Lecture";
  const isToday = date === today;
  const future = date > today;

  return (
    <div className="page max-w-3xl space-y-6 py-8">
      <Link to={`/classes/${klass.id}?tab=recordings`} className="inline-flex items-center gap-1.5 text-sm font-semibold text-ink/55 hover:text-ink">
        <ArrowLeft size={15} /> {klass.name}
      </Link>
      <div className="card overflow-hidden">
        <div className="h-2" style={{ background: klass.color }} />
        <div className="space-y-2 p-6">
          <p className="eyebrow">{number ? `Lecture ${number}` : "Lecture"}</p>
          <h1 className="font-display text-3xl leading-tight text-ink">{klass.name}</h1>
          <p className="flex flex-wrap gap-x-4 gap-y-1 text-sm text-ink/60">
            <span>{formatLongDate(date)}</span>
            {klass.start_time && <span className="inline-flex items-center gap-1"><Clock size={13} /> {formatTime(klass.start_time)}{klass.end_time ? `–${formatTime(klass.end_time)}` : ""}</span>}
            {(klass.location || klass.room) && <span className="inline-flex items-center gap-1"><MapPin size={13} /> {[klass.location, klass.room].filter(Boolean).join(" ")}</span>}
          </p>
        </div>
      </div>

      <div className="card space-y-4 p-6 text-center">
        <p className="text-sm text-ink/65">
          {future ? "This lecture hasn't happened yet." : isToday ? "Not recorded yet." : "This lecture wasn't recorded."}
          {!isToday && !future && " If you have audio from it (a Voice Memo, a classmate's recording), upload it here."}
        </p>
        <div className="flex flex-wrap justify-center gap-2">
          {isToday && inMacApp() && (
            <button className="btn-primary" onClick={() => navigate(`/record?class=${klass.id}&title=${encodeURIComponent(title)}`)}>
              <Mic size={16} /> Record
            </button>
          )}
          {!future && (
            <button className={isToday && inMacApp() ? "btn-ghost" : "btn-primary"} onClick={() => setUploadOpen(true)}>
              <Upload size={16} /> Upload audio
            </button>
          )}
        </div>
      </div>

      <UploadRecording
        open={uploadOpen}
        onClose={() => setUploadOpen(false)}
        defaultClassId={klass.id}
        defaultDate={date}
        defaultTitle={title}
        onDone={(id) => navigate(`/recordings/${id}`)}
      />
    </div>
  );
}
