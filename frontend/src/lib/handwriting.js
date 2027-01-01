// Handwritten pages from the iPad. Everywhere else shows them; nothing here changes the writing.

// A lecture's page goes by its number, like its typed note.
export const pageName = (d) => d.title || (d.kind === "lecture" ? (d.number ? `Lecture ${d.number}` : "Lecture notes") : "Untitled");
export const firstLine = (d) => (d.text || "").split("\n")[0] || (d.blank ? "Blank" : "Handwritten");
// A page on its own, or one for a lecture, that has something on it.
const written = (d) => d.kind === "lecture" && !d.blank;

const spot = (x) => `${x.class_id || ""} ${x.date}`;
// The handwriting for a class's lecture on a day.
export const drawnFor = (drawings, classId, date) => (drawings || []).find((d) => written(d) && d.class_id === classId && d.date === date) || null;

// The ones listed by themselves: your own pages, and a lecture's when it has no typed note to share a row with.
export function loosePages(drawings, notes) {
  const typed = new Set(notes.filter((n) => n.kind === "lecture").map(spot));
  return (drawings || []).filter((d) => d.kind === "page" || (written(d) && !typed.has(spot(d))));
}

// Strips of a page, top to bottom. One very long page is too big for a single canvas.
export function strips(height, most) {
  const out = [];
  for (let top = 0; top < height; top += most) out.push({ top, height: Math.min(most, height - top) });
  return out;
}
