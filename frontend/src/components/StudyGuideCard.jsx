import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { ChevronRight, GraduationCap } from "lucide-react";
import api from "../lib/api";
import { GuideBadge } from "./ClassStudy";

// On an exam or quiz page: a way into its study guide.
export default function StudyGuideCard({ exam, className = "card" }) {
  const [info, setInfo] = useState(null);
  useEffect(() => {
    api.get(`/exams/${exam.id}/guide-status`).then((r) => setInfo(r.data)).catch(() => setInfo(null));
  }, [exam.id]);
  const n = info?.lectures_in_range;
  return (
    <Link to={`/exams/${exam.id}/guide`} className={`${className} sheen group flex items-center gap-4 p-5 transition hover:-translate-y-0.5 hover:shadow-lift`}>
      <span className="flex h-11 w-11 flex-shrink-0 items-center justify-center rounded-full bg-accent/15 text-accent">
        <GraduationCap size={20} />
      </span>
      <span className="min-w-0 flex-1">
        <span className="block font-display text-lg text-ink">Study guide</span>
        <span className="block text-sm text-ink/60">
          {info?.status && info.status !== "none"
            ? "Open the guide Claude wrote from your lectures."
            : n === undefined ? "Have Claude write one from your lectures." : `Have Claude write one from ${n === 1 ? "the 1 lecture" : `the ${n} lectures`} since the last exam.`}
        </span>
      </span>
      {info && info.status !== "none" && <GuideBadge guide={info} />}
      <ChevronRight size={18} className="flex-shrink-0 text-ink/40 transition group-hover:translate-x-0.5" />
    </Link>
  );
}
