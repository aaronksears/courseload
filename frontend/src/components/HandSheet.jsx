import { useEffect, useRef, useState } from "react";
import api from "../lib/api";
import { strips } from "../lib/handwriting";

// pdf.js, fetched the first time a page is opened. Android's web view can't show a PDF by itself.
let library;
const pdfjs = () => (library ||= Promise.all([import("pdfjs-dist/legacy/build/pdf.mjs"), import("pdfjs-dist/legacy/build/pdf.worker.min.mjs?url")])
  .then(([lib, worker]) => { lib.GlobalWorkerOptions.workerSrc = worker.default; return lib; })
  .catch((e) => { library = null; throw e; }));

const TALL = 900; // how much of a page one canvas holds

function Strip({ page, width, top, height, scale }) {
  const ref = useRef(null);
  useEffect(() => {
    const canvas = ref.current;
    let task;
    const draw = () => {
      const sharp = Math.min(window.devicePixelRatio || 1, 3);
      canvas.width = Math.round(width * sharp);
      canvas.height = Math.round(height * sharp);
      task = page.render({ canvasContext: canvas.getContext("2d"), viewport: page.getViewport({ scale: scale * sharp, offsetY: -top * sharp }) });
      task.promise.catch(() => {}); // stopped, because the size changed
    };
    // Only what's near the screen is drawn.
    const seen = new IntersectionObserver((x) => { if (x.some((e) => e.isIntersecting)) { seen.disconnect(); draw(); } }, { rootMargin: "600px" });
    seen.observe(canvas);
    return () => { seen.disconnect(); task?.cancel(); };
  }, [page, width, top, height, scale]);
  return <canvas ref={ref} style={{ display: "block", width, height }} />;
}

// A handwritten page, as wide as there's room for. `peek` shows only the top.
export default function HandSheet({ drawing, zoom = 1, peek = false }) {
  const box = useRef(null);
  const [pages, setPages] = useState(null);
  const [room, setRoom] = useState(0);
  const [error, setError] = useState(null);

  useEffect(() => {
    const o = new ResizeObserver(([e]) => setRoom(Math.floor(e.contentRect.width)));
    o.observe(box.current);
    return () => o.disconnect();
  }, []);

  useEffect(() => {
    let live = true;
    let loading;
    setError(null);
    (async () => {
      const [lib, file] = await Promise.all([pdfjs(), api.get(`/drawings/${drawing.id}/pdf`, { responseType: "arraybuffer" })]);
      if (!live) return;
      loading = lib.getDocument({ data: new Uint8Array(file.data), isEvalSupported: false });
      const doc = await loading.promise;
      const all = [];
      for (let i = 1; i <= (peek ? 1 : doc.numPages); i += 1) all.push(await doc.getPage(i));
      if (live) setPages(all);
    })().catch(() => live && setError("Couldn't open this page. Check your connection."));
    return () => { live = false; loading?.destroy(); };
  }, [drawing.id, drawing.ink_rev, peek]);

  return (
    <div ref={box} className="w-full overflow-x-auto bg-white" role="img" aria-label="Handwriting">
      {error && <p className="alert-error m-4">{error}</p>}
      {!pages && !error && <p className="p-6 text-sm text-quiet">Loading…</p>}
      {room > 0 && pages?.map((page, i) => {
        const size = page.getViewport({ scale: 1 });
        const scale = (room * zoom) / size.width;
        const all = strips(Math.round(size.height * scale), TALL);
        return (peek ? all.slice(0, 1) : all).map((s) => <Strip key={`${i} ${s.top}`} page={page} width={Math.round(room * zoom)} scale={scale} {...s} />);
      })}
    </div>
  );
}
