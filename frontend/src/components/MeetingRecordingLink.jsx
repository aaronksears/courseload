import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { Mic } from "lucide-react";
import api from "../lib/api";

// Recordings for one day, by class: { [classId]: recordingId }.
export function useDayRecordings(isoDate) {
  const [byClass, setByClass] = useState({});
  useEffect(() => {
    let live = true;
    api
      .get("/recordings", { params: { date_from: isoDate, date_to: isoDate } })
      .then((r) => live && setByClass(Object.fromEntries(r.data.filter((x) => x.class_id).map((x) => [x.class_id, x.id]))))
      .catch(() => live && setByClass({}));
    return () => { live = false; };
  }, [isoDate]);
  return byClass;
}

// The small mic on a class meeting in the planners, linking to that day's recording.
export default function MeetingRecordingLink({ recordingId, size = 13 }) {
  if (!recordingId) return null;
  return (
    <Link
      to={`/recordings/${recordingId}`}
      onPointerDown={(e) => e.stopPropagation()}
      className="pointer-events-auto absolute right-1.5 top-1.5 z-10 inline-flex h-6 w-6 items-center justify-center rounded-full bg-surface/90 text-ink/70 shadow-card transition hover:text-accent"
      title="Open this lecture's recording"
      aria-label="Open this lecture's recording"
    >
      <Mic size={size} />
    </Link>
  );
}
