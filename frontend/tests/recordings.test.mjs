// Run from frontend/: npm test
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  formatTimestamp, timeline, toPartTime, toGlobalTime, activeLineIndex, guessClassForTime,
  speakerName, flattenLines, uploadInPieces,
} from "../src/lib/recordings.js";

test("formatTimestamp", () => {
  assert.equal(formatTimestamp(0), "0:00");
  assert.equal(formatTimestamp(65.9), "1:05");
  assert.equal(formatTimestamp(3725), "1:02:05");
});

test("timeline maps between parts and the combined time", () => {
  const tl = timeline([{ id: "a", duration_sec: 60 }, { id: "b", duration_sec: 30 }]);
  assert.deepEqual(toPartTime(tl, 70), { partId: "b", offset: 10 });
  assert.deepEqual(toPartTime(tl, 5), { partId: "a", offset: 5 });
  assert.equal(toGlobalTime(tl, "b", 10), 70);
});

test("activeLineIndex", () => {
  const lines = [{ start: 2 }, { start: 5 }, { start: 9 }];
  assert.equal(activeLineIndex(lines, 1), -1);
  assert.equal(activeLineIndex(lines, 5), 1);
  assert.equal(activeLineIndex(lines, 100), 2);
});

test("guessClassForTime uses meeting days and times with slack", () => {
  const classes = [
    { id: "bio", meeting_days: "M,W,F", start_time: "10:00", end_time: "10:50" },
    { id: "old", meeting_days: "Th", start_time: "10:00", end_time: "10:50", archived: true },
  ];
  assert.equal(guessClassForTime(classes, new Date(2027, 0, 6, 10, 5)), "bio"); // Wednesday
  assert.equal(guessClassForTime(classes, new Date(2027, 0, 6, 9, 50)), "bio"); // 10 min early
  assert.equal(guessClassForTime(classes, new Date(2027, 0, 7, 10, 5)), null); // Thursday, archived class
  assert.equal(guessClassForTime(classes, new Date(2027, 0, 6, 14, 0)), null);
});

test("speakerName", () => {
  assert.equal(speakerName({ SPEAKER_00: "Professor" }, "SPEAKER_00"), "Professor");
  assert.equal(speakerName({}, "SPEAKER_01"), "Speaker 2");
  assert.equal(speakerName({}, ""), "");
});

test("flattenLines shifts later parts", () => {
  const rec = { parts: [
    { id: "a", duration_sec: 60, lines: [{ start: 1, end: 2, text: "x" }] },
    { id: "b", duration_sec: 30, lines: [{ start: 3, end: 4, text: "y" }] },
  ] };
  assert.deepEqual(flattenLines(rec).map((l) => l.start), [1, 63]);
});

test("uploadInPieces sends every piece and follows the server's expected index", async () => {
  const file = new Blob(["0123456789"]);
  const sent = [];
  let lostOnce = false;
  const put = async (i, blob) => {
    sent.push(i);
    if (i === 2 && !lostOnce) { lostOnce = true; return { status: 409, data: { expected: 1 } }; }
    return { status: 200, data: {} };
  };
  const progress = [];
  await uploadInPieces(file, put, { pieceSize: 4, onProgress: (p) => progress.push(p) });
  assert.deepEqual(sent, [0, 1, 2, 1, 2]);
  assert.equal(progress.at(-1), 1);
});

test("uploadInPieces gives up after repeated failures", async () => {
  const put = async () => ({ status: 500, data: { detail: "boom" } });
  await assert.rejects(uploadInPieces(new Blob(["abc"]), put, { pieceSize: 2, retries: 2 }), /boom/);
});
