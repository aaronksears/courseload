import test from "node:test";
import assert from "node:assert/strict";
import { applyLocally, makeSaver, undoPatch } from "../src/lib/saving.js";

const paper = () => ({
  id: "a", status: "in_progress", progress: 33,
  subtasks: [{ id: "1", done: true }, { id: "2", done: false }, { id: "3", done: false }],
});
const ticks = (a) => a.subtasks.map((s) => (s.done ? "x" : "-")).join("");

test("undo brings back the exact checklist after done and not started", () => {
  const before = paper();
  const done = applyLocally(before, { status: "done" });
  assert.equal(ticks(done), "xxx");
  const cleared = applyLocally(done, { status: "not_started" });
  assert.equal(ticks(cleared), "---");
  const back = applyLocally(cleared, undoPatch(before));
  assert.deepEqual(back, before);
});

test("without a checklist, undo restores status and progress", () => {
  const before = { id: "a", status: "in_progress", progress: 40 };
  assert.deepEqual(applyLocally({ ...before, status: "done" }, undoPatch(before)), before);
});

test("reopening never stays at 100%", () => {
  const plain = { id: "a", status: "done", progress: 100 };
  assert.equal(applyLocally(plain, { status: "not_started" }).progress, 0);
  assert.equal(applyLocally(plain, { status: "in_progress" }).progress, 0);
  assert.equal(applyLocally({ ...plain, progress: 40 }, { status: "in_progress" }).progress, 40);
  const again = applyLocally(applyLocally(paper(), { status: "done" }), { status: "in_progress" });
  assert.equal(ticks(again), "xx-");
  assert.equal(again.progress, 67);
});

// A server that answers only when told to.
function setup() {
  const items = { a: { id: "a", status: "not_started" } };
  const calls = [];
  const save = makeSaver({
    read: (id) => items[id],
    write: (id, item) => { items[id] = item; },
    send: (id, patch) => new Promise((ok, fail) => calls.push({ patch, ok: () => ok({ id, ...patch }), fail: () => fail(new Error("offline")) })),
  });
  return { items, calls, save };
}
const settle = () => new Promise((r) => setTimeout(r));

test("two quick clicks show at once, save in order, and end on the second", async () => {
  const { items, calls, save } = setup();
  const one = save("a", { status: "in_progress" });
  const two = save("a", { status: "done" });
  assert.equal(items.a.status, "done");
  await settle();
  assert.equal(calls.length, 1);
  calls[0].ok();
  await one;
  assert.equal(items.a.status, "done"); // the first answer doesn't undo the second click
  await settle();
  calls[1].ok();
  assert.equal((await two).before.status, "in_progress");
  assert.equal(items.a.status, "done");
});

test("a failed save goes back to what the server has", async () => {
  const { items, calls, save } = setup();
  const one = save("a", { status: "in_progress" });
  const two = save("a", { status: "done" });
  await settle();
  calls[0].ok();
  await one;
  await settle();
  calls[1].fail();
  await assert.rejects(two);
  assert.equal(items.a.status, "in_progress");
});
