import { useMemo, useState } from "react";
import { Camera, Play, Download, Trash2, ChevronLeft, ChevronRight } from "lucide-react";
import api from "../lib/api";
import Modal from "./Modal";
import { formatTimestamp } from "../lib/recordings";

// Whiteboard and slide photos from the iPhone app, each pinned to the moment it
// was taken. The one on screen during playback is highlighted.
export default function LecturePhotos({ recording, currentTime, onSeek, onChange }) {
  const photos = useMemo(() => (recording.photos || []).filter((p) => !p.deleted), [recording.photos]);
  const [openIdx, setOpenIdx] = useState(-1);
  const [caption, setCaption] = useState("");
  const [confirmDelete, setConfirmDelete] = useState(false);
  if (photos.length === 0) return null;

  let current = -1;
  photos.forEach((p, i) => { if (p.at_sec <= currentTime + 0.5) current = i; });
  const open = openIdx >= 0 ? photos[openIdx] : null;
  const show = (i) => { setOpenIdx(i); setCaption(photos[i]?.caption || ""); setConfirmDelete(false); };

  const saveCaption = async () => {
    if (!open || caption === (open.caption || "")) return;
    const r = await api.patch(`/photos/${open.id}`, { caption });
    onChange({ ...recording, photos: recording.photos.map((p) => (p.id === open.id ? r.data : p)) });
  };
  const remove = async () => {
    await api.delete(`/photos/${open.id}`);
    onChange({ ...recording, photos: recording.photos.filter((p) => p.id !== open.id) });
    setOpenIdx(-1);
  };

  return (
    <section className="card p-4 sm:p-5">
      <div className="mb-3 flex items-baseline justify-between gap-2">
        <h2 className="flex items-center gap-2 font-display text-lg text-ink"><Camera size={18} /> Photos</h2>
        <span className="text-xs text-ink/50">Added from the iPhone app. Click one to see it, or play from that moment.</span>
      </div>
      <div className="flex gap-3 overflow-x-auto pb-1">
        {photos.map((p, i) => (
          <button
            key={p.id}
            onClick={() => show(i)}
            className={`group relative shrink-0 overflow-hidden rounded-xl border-2 transition ${i === current ? "border-accent" : "border-transparent"}`}
            title={p.caption || `Photo at ${formatTimestamp(p.at_sec)}`}
          >
            <img src={`/api${p.url.replace(/^\/api/, "")}`} alt={p.caption || "Lecture photo"} loading="lazy"
              className="h-24 w-36 object-cover transition group-hover:scale-105" />
            <span className="absolute bottom-1 left-1 rounded-full bg-black/60 px-2 py-0.5 text-[11px] font-semibold tabular-nums text-white">
              {formatTimestamp(p.at_sec)}
            </span>
          </button>
        ))}
      </div>

      <Modal open={!!open} onClose={() => { saveCaption(); setOpenIdx(-1); }} title={open ? `Photo at ${formatTimestamp(open.at_sec)}` : ""} wide>
        {open && (
          <div className="space-y-3">
            <div className="relative">
              <img src={`/api${open.url.replace(/^\/api/, "")}`} alt={open.caption || "Lecture photo"} className="max-h-[65vh] w-full rounded-xl bg-black/5 object-contain" />
              {openIdx > 0 && (
                <button className="icon-btn absolute left-2 top-1/2 -translate-y-1/2 bg-white/80" onClick={() => { saveCaption(); show(openIdx - 1); }} aria-label="Previous photo"><ChevronLeft size={18} /></button>
              )}
              {openIdx < photos.length - 1 && (
                <button className="icon-btn absolute right-2 top-1/2 -translate-y-1/2 bg-white/80" onClick={() => { saveCaption(); show(openIdx + 1); }} aria-label="Next photo"><ChevronRight size={18} /></button>
              )}
            </div>
            <input className="input" placeholder="Add a caption" value={caption} onChange={(e) => setCaption(e.target.value)} onBlur={saveCaption} />
            <div className="flex flex-wrap items-center gap-2">
              <button className="btn-primary !py-1.5" onClick={() => { onSeek(Math.max(0, open.at_sec - 15)); setOpenIdx(-1); }}>
                <Play size={15} /> Play from here
              </button>
              <a className="btn-ghost !py-1.5" href={`/api${open.url.replace(/^\/api/, "")}?download=1`}><Download size={15} /> Download</a>
              {confirmDelete ? (
                <span className="ml-auto flex items-center gap-2 text-sm">
                  Delete this photo?
                  <button className="btn-danger !py-1.5" onClick={remove}>Delete</button>
                  <button className="btn-ghost !py-1.5" onClick={() => setConfirmDelete(false)}>Cancel</button>
                </span>
              ) : (
                <button className="btn-ghost ml-auto !py-1.5" onClick={() => setConfirmDelete(true)}><Trash2 size={15} /> Delete</button>
              )}
            </div>
          </div>
        )}
      </Modal>
    </section>
  );
}
