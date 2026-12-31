// Saving changes to assignments and to-dos. The screen changes at once, an item's changes go to the
// server one at a time in the order they were made, and a change that can't be saved is put back.
// Tested in tests/saving.test.mjs.

// The item as it will look once `patch` is saved. Mirrors apply_status_to_items in backend/app/progress.py.
export function applyLocally(item, patch) {
  const { done_items, ...fields } = patch;
  const next = { ...item, ...fields };
  if (!item.subtasks?.length) {
    // Not started is always 0%, and reopened isn't 100% any more.
    if (patch.status === "not_started" || (patch.status === "in_progress" && next.progress >= 100)) next.progress = 0;
    return next;
  }
  next.progress = item.progress; // set by the checklist, never directly
  const tick = done_items
    ? (s) => done_items.includes(s.id)
    : {
        done: () => true,
        not_started: () => false,
        // Reopened with every step ticked: the last one is left to do.
        in_progress: item.subtasks.every((s) => s.done) ? (s) => s !== item.subtasks.at(-1) : null,
      }[patch.status];
  if (tick) {
    next.subtasks = item.subtasks.map((s) => ({ ...s, done: tick(s) }));
    next.progress = Math.round((100 * next.subtasks.filter((s) => s.done).length) / next.subtasks.length);
  }
  return next;
}

// What to save to bring back an assignment's status, progress and exact checklist.
export function undoPatch(before) {
  const patch = { status: before.status, progress: before.progress };
  if (before.subtasks?.length) patch.done_items = before.subtasks.filter((s) => s.done).map((s) => s.id);
  return patch;
}

// read(id) gives the newest copy, write(id, item) shows one, send(id, patch) saves and answers with the saved item.
export function makeSaver({ read, write, send }) {
  const lines = new Map(); // id -> { tail, waiting, saved }
  return async function save(id, patch) {
    const line = lines.get(id) || { tail: Promise.resolve(), waiting: 0, saved: read(id) };
    lines.set(id, line);
    line.waiting += 1;
    const shown = read(id);
    if (shown) write(id, applyLocally(shown, patch));
    const turn = line.tail.then(() => send(id, patch));
    line.tail = turn.catch(() => {});
    try {
      const item = await turn;
      const before = line.saved;
      line.saved = item;
      return { item, before };
    } finally {
      line.waiting -= 1;
      // Only the last answer is shown, so an earlier one can't undo a newer click.
      if (!line.waiting) {
        lines.delete(id);
        if (line.saved) write(id, line.saved);
      }
    }
  };
}
