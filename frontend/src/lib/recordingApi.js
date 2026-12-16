import api from "./api";
import { uploadInPieces } from "./recordings";

// Upload a file as a new part of a recording: create the part, send the pieces,
// then mark it finished so your Mac picks it up for transcription.
// Pass `partId` to resume an upload that stopped partway.
export async function uploadAudioFile(recordingId, file, { duration = 0, onProgress, partId, onPart } = {}) {
  let id = partId;
  if (!id) {
    const startedMs = (file.lastModified || Date.now()) - (duration || 0) * 1000;
    const res = await api.post(`/recordings/${recordingId}/parts`, {
      source: "upload",
      original_name: file.name || "recording.m4a",
      content_type: file.type || "",
      started_at: new Date(startedMs).toISOString(),
    });
    id = res.data.id;
    onPart?.(id);
  }
  const put = (i, blob) =>
    api
      .put(`/parts/${id}/chunks/${i}`, blob, {
        headers: { "Content-Type": "application/octet-stream" },
        validateStatus: () => true,
      })
      .then((r) => ({ status: r.status, data: r.data }));
  await uploadInPieces(file, put, { onProgress });
  const done = await api.post(`/parts/${id}/finish`, { duration_sec: duration || null });
  return done.data;
}

// The length of an audio or video file in seconds, or 0 if the browser can't tell.
export function readDuration(file) {
  return new Promise((resolve) => {
    const url = URL.createObjectURL(file);
    const el = document.createElement(file.type?.startsWith("video") ? "video" : "audio");
    const finish = (v) => {
      URL.revokeObjectURL(url);
      resolve(Number.isFinite(v) && v > 0 ? v : 0);
    };
    el.preload = "metadata";
    el.onloadedmetadata = () => finish(el.duration);
    el.onerror = () => finish(0);
    setTimeout(() => finish(0), 8000);
    el.src = url;
  });
}
