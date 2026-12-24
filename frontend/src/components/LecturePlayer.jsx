import { useCallback, useEffect, useImperativeHandle, useMemo, useRef, useState, forwardRef } from "react";
import { Play, Pause, RotateCcw, RotateCw, Star } from "lucide-react";
import { formatTimestamp, timeline, totalDuration, toPartTime } from "../lib/recordings";
import { inMacApp } from "../lib/macApp";

const RATES = [1, 1.25, 1.5, 2];

const typing = (el) => el && (el.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(el.tagName));

/* Plays a recording's parts back to back as one timeline.
 * ref.seek(t) jumps to t seconds on the combined timeline and keeps playing
 * from there until paused. Parts whose audio was deleted are skipped. */
const LecturePlayer = forwardRef(function LecturePlayer({ parts, marks = [], photos = [], onTime, onPlayingChange, onMark }, ref) {
  const audio = useRef(null);
  const [durations, setDurations] = useState({}); // measured lengths for parts the server doesn't know yet
  const [partIndex, setPartIndex] = useState(() => Math.max(0, parts.findIndex((p) => !p.audio_deleted_at)));
  const [time, setTime] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [rate, setRate] = useState(1);
  const pending = useRef(null); // { offset, play } to apply once the next part loads

  const sized = useMemo(
    () => parts.map((p) => ({ ...p, duration_sec: p.duration_sec || durations[p.id] || 0 })),
    [parts, durations]
  );
  const tl = useMemo(() => timeline(sized), [sized]);
  const total = totalDuration(tl);
  const playable = (i) => i >= 0 && i < parts.length && !parts[i].audio_deleted_at && parts[i].status !== "recording";
  const anyPlayable = parts.some((_, i) => playable(i));
  const part = parts[partIndex];

  useEffect(() => { onPlayingChange?.(playing); }, [playing, onPlayingChange]);
  useEffect(() => { if (audio.current) audio.current.playbackRate = rate; }, [rate, partIndex]);

  const loadPart = useCallback((i, offset, play) => {
    if (i === partIndex && audio.current) {
      audio.current.currentTime = offset;
      if (play) audio.current.play().catch(() => {});
    } else {
      pending.current = { offset, play };
      setPartIndex(i);
    }
  }, [partIndex]);

  const seek = useCallback((t, play = true) => {
    const target = Math.max(0, Math.min(t, total || t));
    const pt = toPartTime(tl, target);
    if (!pt) return;
    let i = parts.findIndex((p) => p.id === pt.partId);
    let offset = pt.offset;
    if (!playable(i)) {
      const next = parts.findIndex((_, j) => j > i && playable(j));
      if (next < 0) return;
      i = next;
      offset = 0;
    }
    setTime(target);
    onTime?.(target);
    loadPart(i, offset, play);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tl, total, parts, loadPart, onTime]);

  const toggle = useCallback(() => {
    const el = audio.current;
    if (!el) return;
    if (el.paused) el.play().catch(() => {});
    else el.pause();
  }, []);

  useImperativeHandle(ref, () => ({ seek, toggle, time: () => time }), [seek, toggle, time]);

  // Space plays and pauses (unless you're typing somewhere).
  useEffect(() => {
    const onKey = (e) => {
      if (e.key !== " " || typing(document.activeElement) || e.metaKey || e.ctrlKey) return;
      if (document.querySelector("[data-modal-open]")) return;
      e.preventDefault();
      toggle();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [toggle]);

  const onLoaded = () => {
    const el = audio.current;
    if (part && !part.duration_sec && Number.isFinite(el.duration) && el.duration > 0) {
      setDurations((d) => ({ ...d, [part.id]: el.duration }));
    }
    el.playbackRate = rate;
    if (pending.current) {
      const { offset, play } = pending.current;
      pending.current = null;
      el.currentTime = offset;
      if (play) el.play().catch(() => {});
    }
  };

  const onTimeUpdate = () => {
    const seg = tl[partIndex];
    if (!seg) return;
    const t = seg.offset + audio.current.currentTime;
    setTime(t);
    onTime?.(t);
  };

  const onEnded = () => {
    const next = parts.findIndex((_, j) => j > partIndex && playable(j));
    if (next >= 0) loadPart(next, 0, true);
    else setPlaying(false);
  };

  const skip = (d) => seek(time + d, !audio.current?.paused);

  if (!anyPlayable) {
    const uploading = parts.some((p) => p.status === "recording");
    return (
      <div className="card p-6 text-sm text-ink/55">
        {parts.length === 0 ? "No audio yet." : uploading ? "The audio is still uploading." : "The audio for this recording was deleted. The transcript is kept below."}
      </div>
    );
  }

  return (
    <div className={`card sticky z-30 px-4 py-3 sm:px-5 ${inMacApp() ? "top-14" : "top-[4.5rem]"}`}>
      <audio
        ref={audio}
        src={part && playable(partIndex) ? `/api/parts/${part.id}/audio` : undefined}
        preload="metadata"
        onLoadedMetadata={onLoaded}
        onTimeUpdate={onTimeUpdate}
        onPlay={() => setPlaying(true)}
        onPause={() => setPlaying(false)}
        onEnded={onEnded}
      />
      <div className="flex flex-wrap items-center gap-x-2 gap-y-2 sm:flex-nowrap sm:gap-3">
        <button className="icon-btn" onClick={() => skip(-15)} aria-label="Back 15 seconds" title="Back 15 seconds">
          <RotateCcw size={18} />
        </button>
        <button
          onClick={toggle}
          aria-label={playing ? "Pause" : "Play"}
          title={playing ? "Pause (space)" : "Play (space)"}
          className="flex h-11 w-11 flex-shrink-0 items-center justify-center rounded-full bg-accent text-accent-ink shadow-card transition hover:brightness-110"
        >
          {playing ? <Pause size={20} /> : <Play size={20} className="translate-x-px" />}
        </button>
        <button className="icon-btn" onClick={() => skip(15)} aria-label="Forward 15 seconds" title="Forward 15 seconds">
          <RotateCw size={18} />
        </button>

        {/* On a phone the scrubber gets its own row under the buttons. */}
        <div className="order-last flex w-full items-center gap-2 sm:order-none sm:w-auto sm:flex-1 sm:gap-3">
          <span className="w-12 text-right text-xs tabular-nums text-ink/60">{formatTimestamp(time)}</span>
          <div className="relative flex-1">
            <input
              type="range"
              min={0}
              max={Math.max(total, 0.1)}
              step={0.1}
              value={Math.min(time, total || 0)}
              onChange={(e) => seek(Number(e.target.value), !audio.current?.paused)}
              aria-label="Position"
              className="relative z-10 w-full cursor-pointer accent-[rgb(var(--accent))]"
            />
            {total > 0 && (
              <div className="pointer-events-none absolute inset-x-0 -top-1.5 h-2">
                {tl.slice(1).map((s) => (
                  <span key={s.partId} title="Recording resumed" className="absolute top-0 h-2 w-0.5 rounded bg-ink/40" style={{ left: `${(s.offset / total) * 100}%` }} />
                ))}
                {photos.filter((p) => !p.deleted).map((p) => (
                  <span key={p.id} title={`Photo at ${formatTimestamp(p.at_sec)}`} className="absolute top-0.5 h-1.5 w-1.5 -translate-x-1/2 rounded-sm bg-ink/50" style={{ left: `${(p.at_sec / total) * 100}%` }} />
                ))}
                {marks.map((m) => (
                  <Star key={m} size={9} className="absolute -top-0.5 -translate-x-1/2 fill-current text-accent" style={{ left: `${(m / total) * 100}%` }} />
                ))}
              </div>
            )}
          </div>
          <span className="w-12 text-xs tabular-nums text-ink/60">{formatTimestamp(total)}</span>
        </div>

        <span className="ml-auto flex items-center gap-1 sm:ml-0">
          <button
            className="rounded-full border border-line px-2.5 py-1 text-xs font-semibold tabular-nums text-ink/70 transition hover:text-ink"
            onClick={() => setRate(RATES[(RATES.indexOf(rate) + 1) % RATES.length])}
            title="Playback speed"
          >
            {rate}x
          </button>
          {onMark && (
            <button className="icon-btn" onClick={() => onMark(time)} aria-label="Mark this moment as important" title="Mark this moment as important">
              <Star size={17} />
            </button>
          )}
        </span>
      </div>
    </div>
  );
});

export default LecturePlayer;
