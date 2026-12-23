import api from "./api";
import { clientId, listDrafts, readDraft, writeDraft } from "./notes";

const store = typeof window !== "undefined" ? window.localStorage : null;
const open = new Set(); // notes being typed in right now; their editor does the saving

export const noteStorage = store;
export const holdNote = (id) => { open.add(id); return () => open.delete(id); };

export const sendNote = (id, body) => api.patch(`/notes/${id}`, { ...body, client: clientId(store) }).then((r) => r.data);
export const newNote = (body) => api.post("/notes", body).then((r) => r.data.note);
export const openLectureNote = (classId, date) => api.post("/notes/lecture", { class_id: classId, date }).then((r) => r.data.note);

let sending = false;
// Send anything typed on this device that never reached the server (it was closed with no signal).
export async function sendDrafts(userId) {
  if (sending || !store || !userId) return;
  sending = true;
  try {
    for (const d of listDrafts(store, userId)) {
      if (open.has(d.id)) continue;
      try {
        await sendNote(d.id, { body: d.body, base_rev: d.base });
      } catch {
        continue; // still here for next time
      }
      if (readDraft(store, d.key)?.body === d.body && !open.has(d.id)) writeDraft(store, d.key, null);
    }
  } finally {
    sending = false;
  }
}
