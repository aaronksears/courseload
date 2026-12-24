import { useEffect, useMemo, useState } from "react";
import { Link, Navigate, useNavigate, useParams } from "react-router-dom";
import { ArrowLeft, Clock, MapPin, Mic, Upload } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import { canRecord, openRecorder } from "../lib/androidApp";
import { lectureDates } from "../lib/lectures";
import { useTerms } from "../lib/terms";
import { formatTime } from "../lib/dates";
import { formatLongDate } from "../lib/recordingDates";
import { localISODate } from "../lib/recordings";
import UploadRecording from "../components/UploadRecording";
import LectureNote from "../components/LectureNote";
import { useBackdrop } from "../lib/backdrop";

// One class meeting. If it has a recording this is that recording's page;
// otherwise it's a page to record or upload it.
export default function Lecture() {
  const { classId, date } = useParams();
  const navigate = useNavigate();
  const { allClasses } = useData();
  const klass = allClasses.find((c) => c.id === classId);
  useBackdrop([klass]);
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

  if (recs === null || !allClasses.length) return <div className="page page-narrow py-8 text-sm text-ink/50">Loading…</div>;
  if (recs.length) {
    const best = [...recs].sort((a, b) => (b.duration_sec || 0) - (a.duration_sec || 0))[0];
    return <Navigate to={`/recordings/${best.id}`} replace />;
  }
  if (!klass) return <div className="page page-narrow py-8 text-sm text-ink/60">Class not found. <Link to="/" className="text-accent underline">Home</Link></div>;

  const title = number ? `Lecture ${number}` : "Lecture";
  const isToday = date === today;
  const future = date > today;

  const mac = canRecord();
  return (
    <div className="page page-narrow space-y-6 py-8">
      <button
        onClick={() => navigate(`/classes/${klass.id}?tab=lectures`)}
        className="back-link"
      >
        <ArrowLeft size={16} /> {klass.name}
      </button>

      {/* Same header as a recording's page, so a lecture looks the same before and after it's recorded. */}
      <div className="card relative">
        <div className="detail-strip" style={{ backgroundColor: klass.color }} />
        <div className="flex flex-wrap items-start justify-between gap-4 p-6">
          <div className="min-w-0">
            <div className="detail-eyebrow" style={{ color: klass.color }}>
              {klass.name} · Lecture
            </div>
            <h1 className="detail-title">{title}</h1>
            <p className="detail-meta">
              <span>{formatLongDate(date)}</span>
              {klass.start_time && <span className="inline-flex items-center gap-1"><Clock size={13} /> {formatTime(klass.start_time)}{klass.end_time ? `–${formatTime(klass.end_time)}` : ""}</span>}
              {(klass.location || klass.room) && <span className="inline-flex items-center gap-1"><MapPin size={13} /> {[klass.location, klass.room].filter(Boolean).join(" ")}</span>}
              <span className="rounded-full bg-ink/5 px-2 py-0.5 text-xs font-semibold text-ink/55">{future ? "Upcoming" : "Not recorded"}</span>
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            {isToday && mac && (
              <button className="btn-primary" onClick={() => openRecorder(navigate, { classId: klass.id, title })}>
                <Mic size={15} /> Record
              </button>
            )}
            {!future && (
              <button className={isToday && mac ? "btn-ghost" : "btn-primary"} onClick={() => setUploadOpen(true)}>
                <Upload size={15} /> Upload audio
              </button>
            )}
          </div>
        </div>
      </div>

      <div className="card p-6 text-sm text-ink/60">
        {future
          ? "This lecture hasn't happened yet. On the day, you can record it here in the Mac or Android app."
          : isToday
            ? (mac ? "Press Record when class starts, or upload audio afterwards. The transcript and summary will appear here." : "Record it in the CourseLoad app on a Mac, iPhone or Android phone, or upload audio afterwards. The transcript and summary will appear here.")
            : "This lecture wasn't recorded. If you have audio from it (a Voice Memo, a classmate's recording), upload it and the transcript and summary will appear here."}
      </div>

      <LectureNote classId={klass.id} date={date} />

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
