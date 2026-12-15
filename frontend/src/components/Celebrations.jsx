import { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { startOfWeek, endOfWeek, parseISO, format, addDays } from "date-fns";
import { useAppearance } from "../lib/theme";
import { useData } from "../context/DataContext";
import { typeInfo } from "../lib/constants";
import { toISODate } from "../lib/dates";

/* Small, quiet celebrations:
 * - finishing an exam, a project, or anything worth 50+ points: a burst of
 *   little arches and dots from where you clicked, and a note;
 * - finishing the last open assignment of a week (three or more): rainbow
 *   arches rise from the bottom of the screen.
 * Turned off in Settings > Appearance. With reduced motion, only the note shows.
 */

const BIG_TYPES = new Set(["exam", "project"]);
const effectiveDate = (a) => a.scheduled_date || a.preferred_date || a.due_date;
const isBig = (a) => BIG_TYPES.has(a.type) || parseFloat(a.points) >= 50;

const NOTES = {
  exam: ["Exam done.", "That's one off your plate."],
  project: ["Project finished.", "All that work, wrapped up."],
  points: ["Big one, done.", "Nicely handled."],
};

function cssColor(name) {
  const v = getComputedStyle(document.documentElement).getPropertyValue(`--${name}`).trim();
  return v ? `rgb(${v.split(/\s+/).join(",")})` : "#888";
}

// Canvas particles: small arches and dots that pop out, drift and fade.
function burst(canvas, origin, colors) {
  const ctx = canvas.getContext("2d");
  const dpr = window.devicePixelRatio || 1;
  canvas.width = innerWidth * dpr;
  canvas.height = innerHeight * dpr;
  ctx.scale(dpr, dpr);
  const parts = Array.from({ length: 34 }, (_, i) => {
    const angle = -Math.PI / 2 + (Math.random() - 0.5) * Math.PI * 1.35;
    const speed = 4 + Math.random() * 6;
    return {
      x: origin.x,
      y: origin.y,
      vx: Math.cos(angle) * speed,
      vy: Math.sin(angle) * speed,
      r: 4 + Math.random() * 5,
      rot: Math.random() * Math.PI,
      vr: (Math.random() - 0.5) * 0.2,
      arch: i % 3 !== 0,
      color: colors[i % colors.length],
    };
  });
  const start = performance.now();
  const LIFE = 1500;
  let frame;
  const tick = (now) => {
    const t = (now - start) / LIFE;
    ctx.clearRect(0, 0, innerWidth, innerHeight);
    if (t >= 1) return;
    for (const p of parts) {
      p.vy += 0.22;
      p.vx *= 0.985;
      p.x += p.vx;
      p.y += p.vy;
      p.rot += p.vr;
      ctx.save();
      ctx.globalAlpha = Math.max(0, 1 - t * t);
      ctx.translate(p.x, p.y);
      ctx.rotate(p.rot);
      ctx.strokeStyle = p.color;
      ctx.fillStyle = p.color;
      if (p.arch) {
        ctx.lineWidth = 2.5;
        ctx.lineCap = "round";
        ctx.beginPath();
        ctx.arc(0, 0, p.r, Math.PI, 0);
        ctx.stroke();
      } else {
        ctx.beginPath();
        ctx.arc(0, 0, p.r * 0.45, 0, Math.PI * 2);
        ctx.fill();
      }
      ctx.restore();
    }
    frame = requestAnimationFrame(tick);
  };
  frame = requestAnimationFrame(tick);
  return () => cancelAnimationFrame(frame);
}

// Concentric arches that rise from the bottom of the screen, then sink away.
function Arches({ colors }) {
  const bands = [colors[0], colors[1], colors[2], colors[0], colors[1]];
  return (
    <motion.svg
      className="pointer-events-none fixed bottom-0 left-0 right-0 z-[70] mx-auto"
      style={{ width: "min(720px, 100vw)" }}
      viewBox="0 0 720 380"
      initial={{ y: 380, opacity: 0 }}
      animate={{ y: 0, opacity: 1 }}
      exit={{ y: 380, opacity: 0 }}
      transition={{ type: "spring", duration: 1.1, bounce: 0.18 }}
      aria-hidden="true"
    >
      {bands.map((c, i) => {
        const r = 340 - i * 46;
        return (
          <motion.path
            key={i}
            d={`M ${360 - r} 380 A ${r} ${r} 0 0 1 ${360 + r} 380`}
            fill="none"
            stroke={c}
            strokeOpacity={0.7}
            strokeWidth={24}
            strokeLinecap="round"
            initial={{ pathLength: 0 }}
            animate={{ pathLength: 1 }}
            transition={{ duration: 0.9, delay: 0.15 + i * 0.09, ease: "easeOut" }}
          />
        );
      })}
    </motion.svg>
  );
}

export default function Celebrations() {
  const { prefs } = useAppearance();
  const { classes } = useData();
  const canvasRef = useRef(null);
  const lastPointer = useRef(null);
  const [note, setNote] = useState(null); // { title, body, key }
  const [arches, setArches] = useState(false);
  const classesRef = useRef(classes);
  classesRef.current = classes;
  const showSundayRef = useRef(prefs.showSunday);
  showSundayRef.current = prefs.showSunday;

  // Remember where the last click was, so a burst starts from the circle you pressed.
  useEffect(() => {
    const onDown = (e) => (lastPointer.current = { x: e.clientX, y: e.clientY, at: Date.now() });
    window.addEventListener("pointerdown", onDown, true);
    return () => window.removeEventListener("pointerdown", onDown, true);
  }, []);

  useEffect(() => {
    if (!prefs.celebrations) return;
    const reduced = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
    let stopBurst = null;
    const timers = [];

    const onFinished = ({ detail: { assignment: a, assignments } }) => {
      const day = parseISO(effectiveDate(a));
      const from = toISODate(startOfWeek(day));
      const to = toISODate(endOfWeek(day));
      const week = assignments.filter((x) => {
        const d = effectiveDate(x);
        return d >= from && d <= to;
      });
      const weekCleared = week.length >= 3 && week.every((x) => x.status === "done");
      if (!weekCleared && !isBig(a)) return;

      const klass = classesRef.current.find((c) => c.id === a.class_id);
      const colors = [cssColor("accent"), cssColor("bloom"), klass?.color || typeInfo(a.type).color];

      if (weekCleared) {
        setNote({
          key: Date.now(),
          title: "Week cleared.",
          body: `All ${week.length} for the week of ${format(addDays(startOfWeek(day), showSundayRef.current ? 0 : 1), "MMM d")} are done. Go enjoy it.`,
        });
        if (!reduced) {
          setArches(colors);
          timers.push(setTimeout(() => setArches(false), 2600));
        }
      } else {
        const [title, body] = NOTES[BIG_TYPES.has(a.type) ? a.type : "points"];
        setNote({ key: Date.now(), title, body: `${a.title}. ${body}` });
      }
      if (!reduced && canvasRef.current) {
        const p = lastPointer.current;
        const origin = p && Date.now() - p.at < 4000 ? p : { x: innerWidth / 2, y: innerHeight * 0.7 };
        stopBurst?.();
        stopBurst = burst(canvasRef.current, origin, colors);
      }
      timers.push(setTimeout(() => setNote(null), weekCleared ? 4200 : 3200));
    };
    window.addEventListener("courseload:finished", onFinished);
    return () => {
      window.removeEventListener("courseload:finished", onFinished);
      stopBurst?.();
      timers.forEach(clearTimeout);
    };
  }, [prefs.celebrations]);

  return (
    <>
      <canvas ref={canvasRef} className="pointer-events-none fixed inset-0 z-[70] h-full w-full" aria-hidden="true" />
      <AnimatePresence>{arches && <Arches key="arches" colors={arches} />}</AnimatePresence>
      <AnimatePresence>
        {note && (
          <div key={note.key} className="pointer-events-none fixed inset-x-0 bottom-[max(1.5rem,env(safe-area-inset-bottom))] z-[71] flex justify-center px-4">
            <motion.div
              role="status"
              initial={{ opacity: 0, y: 16, scale: 0.97 }}
              animate={{ opacity: 1, y: 0, scale: 1 }}
              exit={{ opacity: 0, y: 10 }}
              transition={{ type: "spring", duration: 0.45, bounce: 0.3 }}
              className="w-full max-w-[26rem] rounded-card border border-line bg-surface px-5 py-4 text-center shadow-lift"
            >
              <p className="font-display text-2xl text-ink">{note.title}</p>
              <p className="mt-0.5 text-sm text-ink/65">{note.body}</p>
            </motion.div>
          </div>
        )}
      </AnimatePresence>
    </>
  );
}
