// Helpers for lecture recordings. Kept free of React and axios so they can be
// tested with `npm test`.

export const KINDS = [
  { value: "lecture", label: "Lecture" },
  { value: "review", label: "Review" },
  { value: "other", label: "Other" },
];

export const STATUS_LABELS = {
  empty: "No audio yet",
  recording: "Uploading",
  waiting: "Waiting for your Mac",
  transcribing: "Transcribing",
  transcribed: "Ready",
  failed: "Failed",
};

const DAY_CODES = ["Su", "M", "Tu", "W", "Th", "F", "Sa"];

export function formatTimestamp(sec) {
  const s = Math.max(0, Math.floor(sec || 0));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const r = String(s % 60).padStart(2, "0");
  return h ? `${h}:${String(m).padStart(2, "0")}:${r}` : `${m}:${r}`;
}

export function formatDuration(sec) {
  const mins = Math.round((sec || 0) / 60);
  if (mins < 1) return sec > 0 ? "<1 min" : "";
  const h = Math.floor(mins / 60);
  return h ? `${h} h ${mins % 60} min` : `${mins} min`;
}

export function formatBytes(n) {
  if (!n) return "0 MB";
  if (n < 1024 * 1024) return `${Math.max(1, Math.round(n / 1024))} KB`;
  if (n < 1024 ** 3) return `${(n / 1024 / 1024).toFixed(n < 10 * 1024 * 1024 ? 1 : 0)} MB`;
  return `${(n / 1024 ** 3).toFixed(2)} GB`;
}

// Parts play back to back. Each gets an offset on the combined timeline.
export function timeline(parts) {
  let offset = 0;
  return (parts || []).map((p) => {
    const seg = { partId: p.id, offset, duration: p.duration_sec || 0 };
    offset += seg.duration;
    return seg;
  });
}

export function totalDuration(tl) {
  const last = tl[tl.length - 1];
  return last ? last.offset + last.duration : 0;
}

export function toPartTime(tl, t) {
  if (!tl.length) return null;
  for (let i = 0; i < tl.length; i++) {
    const seg = tl[i];
    if (t < seg.offset + seg.duration || i === tl.length - 1) {
      return { partId: seg.partId, offset: Math.max(0, Math.min(t - seg.offset, seg.duration || Infinity)) };
    }
  }
  return null;
}

export function toGlobalTime(tl, partId, offset) {
  const seg = tl.find((s) => s.partId === partId);
  return seg ? seg.offset + offset : offset;
}

// lines: [{start}] sorted by start, on the combined timeline. Returns the last line that has started.
export function activeLineIndex(lines, t) {
  let lo = 0;
  let hi = lines.length - 1;
  let found = -1;
  while (lo <= hi) {
    const mid = (lo + hi) >> 1;
    if (lines[mid].start <= t) {
      found = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return found;
}

// All transcript lines of a recording on the combined timeline, with their part.
export function flattenLines(recording) {
  const tl = timeline(recording?.parts);
  const out = [];
  (recording?.parts || []).forEach((p, i) => {
    for (const l of p.lines || []) {
      out.push({ ...l, partId: p.id, partIndex: i, start: tl[i].offset + l.start, end: tl[i].offset + l.end });
    }
  });
  return out;
}

export function speakerName(names, id) {
  if (!id) return "";
  if (names && names[id]) return names[id];
  const n = /(\d+)/.exec(id);
  return n ? `Speaker ${Number(n[1]) + 1}` : id;
}

const toMin = (hhmm) => {
  if (!hhmm) return null;
  const [h, m] = hhmm.split(":").map(Number);
  return Number.isNaN(h) ? null : h * 60 + (m || 0);
};

// The class meeting at this moment (15 minutes of slack either side), if any.
export function guessClassForTime(classes, date) {
  const d = new Date(date);
  const code = DAY_CODES[d.getDay()];
  const now = d.getHours() * 60 + d.getMinutes();
  const hit = (classes || []).find((c) => {
    if (c.archived) return false;
    const days = (c.meeting_days || "").split(",").map((s) => s.trim());
    const start = toMin(c.start_time);
    const end = toMin(c.end_time);
    return days.includes(code) && start !== null && end !== null && now >= start - 15 && now <= end + 15;
  });
  return hit ? hit.id : null;
}

export const localISODate = (d) => {
  const x = new Date(d);
  return `${x.getFullYear()}-${String(x.getMonth() + 1).padStart(2, "0")}-${String(x.getDate()).padStart(2, "0")}`;
};

export const PIECE_SIZE = 8 * 1024 * 1024;

// Sends a file in numbered pieces. `put(index, blob)` does one request and
// resolves to { status, data }. A lost reply is safe: the server accepts a
// re-sent last piece, and on 409 says which piece it expects next.
export async function uploadInPieces(file, put, { onProgress, pieceSize = PIECE_SIZE, retries = 3 } = {}) {
  const count = Math.max(1, Math.ceil(file.size / pieceSize));
  let i = 0;
  let failures = 0;
  while (i < count) {
    const blob = file.slice(i * pieceSize, Math.min(file.size, (i + 1) * pieceSize));
    let res;
    try {
      res = await put(i, blob);
    } catch (err) {
      res = { status: err?.response?.status || 0, data: err?.response?.data };
    }
    if (res.status === 200) {
      i += 1;
      failures = 0;
      onProgress?.(i / count);
    } else if (res.status === 409 && typeof res.data?.expected === "number") {
      i = res.data.expected;
    } else if (++failures > retries) {
      throw new Error(res.data?.detail || "Upload failed. Check your connection and try again.");
    }
  }
}
