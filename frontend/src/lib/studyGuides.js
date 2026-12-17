// Helpers for exam study guides. Plain functions so `npm test` can check them.

export const MATERIAL_ACCEPT = ".pdf,.pptx,.docx,.txt,.md,.markdown,.csv,.tex,application/pdf,text/plain";

// Matches the server's estimate in study_guides.py: ~1.35 tokens per word plus the
// prompt, and about 12k tokens out (the guide plus Claude's thinking).
export const GUIDE_OUTPUT_TOKENS = 12000;

export function lectureWords(lecture, source) {
  if (source !== "transcripts" && lecture.has_summary) return { words: lecture.summary_words, kind: "summary" };
  if (lecture.has_transcript) return { words: lecture.transcript_words, kind: "transcript" };
  return { words: lecture.summary_words, kind: "summary" };
}

export function guideTokens({ lectures, recordingIds, source, materials, materialIds }) {
  const pickedLectures = new Set(recordingIds);
  const pickedMaterials = new Set(materialIds);
  const lectureTotal = lectures.filter((l) => pickedLectures.has(l.id)).reduce((n, l) => n + (lectureWords(l, source).words || 0), 0);
  const materialTotal = materials.filter((m) => m.usable && pickedMaterials.has(m.id)).reduce((n, m) => n + (m.words || 0), 0);
  return {
    lectureWords: lectureTotal,
    materialWords: materialTotal,
    tokensIn: Math.floor((lectureTotal + materialTotal) * 1.35) + 1500,
    tokensOut: GUIDE_OUTPUT_TOKENS,
  };
}

// Lectures on or after the previous exam and before this one (dates are YYYY-MM-DD).
export function inRange(lecture, start, end) {
  return (!start || lecture.date >= start) && (!end || lecture.date < end);
}

export function guideStatusLabel(guide) {
  if (!guide || guide.status === "none") return null;
  if (guide.status === "queued") return { label: "Being written", tone: "bg-accent/15 text-accent" };
  if (guide.status === "failed") return { label: "Didn't work", tone: "bg-danger/10 text-danger" };
  return { label: "Ready", tone: "bg-success/15 text-success" };
}

// The full address of a share link, for copying.
export function shareUrl(path, origin = typeof window !== "undefined" ? window.location.origin : "") {
  return `${origin}${path}`;
}
