import test from "node:test";
import assert from "node:assert/strict";

const sent = [];
let deliver;
globalThis.window = {
  courseloadAndroid: {
    postMessage: (s) => sent.push(JSON.parse(s)),
    addEventListener: (_, fn) => { deliver = (o) => fn({ data: JSON.stringify(o) }); },
  },
};
const { androidRequest, onAndroidEvent, openRecorder, themeColors, handleMessage } = await import("../src/lib/androidApp.js");

test("a request gets its own reply, and errors reject", async () => {
  const a = androidRequest("state");
  const b = androidRequest("update.check");
  const [ia, ib] = sent.splice(0).map((m) => m.id);
  deliver({ id: ib, error: "No connection" });
  deliver({ id: ia, result: { build: 3 } });
  assert.deepEqual(await a, { build: 3 });
  await assert.rejects(b, /No connection/);
});

test("events reach listeners until they unsubscribe, and junk is ignored", () => {
  const seen = [];
  const off = onAndroidEvent((m) => seen.push(m.path));
  handleMessage("not json");
  deliver({ event: "navigate", path: "/week" });
  off();
  deliver({ event: "navigate", path: "/day" });
  assert.deepEqual(seen, ["/week"]);
});

test("Record opens the native recorder on Android and the Record page elsewhere", () => {
  const went = [];
  openRecorder((p) => went.push(p), { classId: "c1", title: "Lecture 4" });
  assert.deepEqual(sent.splice(0), [{ type: "record", classId: "c1", title: "Lecture 4" }]);
  const saved = window.courseloadAndroid;
  delete window.courseloadAndroid;
  openRecorder((p) => went.push(p), { classId: "c1", title: "Lecture 4" });
  openRecorder((p) => went.push(p));
  window.courseloadAndroid = saved;
  assert.deepEqual(went, ["/record?class=c1&title=Lecture+4", "/record"]);
});

test("theme colors are read from the page's variables", () => {
  const c = themeColors({ getPropertyValue: (n) => (n === "--accent-ink" ? " 1 2 3 " : "") });
  assert.equal(c["accent-ink"], "1 2 3");
});
