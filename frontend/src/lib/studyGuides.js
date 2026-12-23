// Helpers for exam study guides. Plain functions so `npm test` can check them.

export const MATERIAL_ACCEPT = ".pdf,.pptx,.docx,.txt,.md,.markdown,.csv,.tex,application/pdf,text/plain";

export function lectureWords(lecture, source) {
  if (source !== "transcripts" && lecture.has_summary) return { words: lecture.summary_words, chars: lecture.summary_chars, kind: "summary" };
  if (lecture.has_transcript) return { words: lecture.transcript_words, chars: lecture.transcript_chars, kind: "transcript" };
  return { words: lecture.summary_words, chars: lecture.summary_chars, kind: "summary" };
}

// Matches the server's estimate in study_guides.py. `base` is guide_estimate from the Claude
// settings: the tokens before any lecture is added, the length of a guide, and the size of a token.
export function guideTokens({ lectures, recordingIds, source, materials, materialIds, notes = [], noteIds = [], base }) {
  const pickedLectures = new Set(recordingIds);
  const pickedMaterials = new Set(materialIds);
  const used = lectures.filter((l) => pickedLectures.has(l.id)).map((l) => lectureWords(l, source));
  const usedMaterials = materials.filter((m) => m.usable && pickedMaterials.has(m.id));
  const pickedNotes = new Set(noteIds);
  const usedNotes = notes.filter((n) => pickedNotes.has(n.id));
  const sum = (list, key) => list.reduce((n, x) => n + (x[key] || 0), 0);
  const chars = sum(used, "chars") + sum(usedMaterials, "chars") + sum(usedNotes, "chars");
  return {
    lectureWords: sum(used, "words"),
    materialWords: sum(usedMaterials, "words"),
    noteWords: sum(usedNotes, "words"),
    tokensIn: base.input_tokens + Math.round(chars / base.chars_per_token),
    tokensOut: base.output_tokens,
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
