import test from "node:test";
import assert from "node:assert/strict";
import { guideTokens, inRange, lectureWords, guideStatusLabel } from "../src/lib/studyGuides.js";

const lectures = [
  { id: "a", date: "2027-01-06", has_summary: true, has_transcript: true, summary_words: 400, transcript_words: 7000, summary_chars: 2400, transcript_chars: 45000 },
  { id: "b", date: "2027-01-08", has_summary: false, has_transcript: true, summary_words: 0, transcript_words: 6000, summary_chars: 0, transcript_chars: 39000 },
];

test("summaries are used where there are some, transcripts otherwise", () => {
  assert.deepEqual(lectureWords(lectures[0], "summaries"), { words: 400, chars: 2400, kind: "summary" });
  assert.deepEqual(lectureWords(lectures[1], "summaries"), { words: 6000, chars: 39000, kind: "transcript" });
  assert.deepEqual(lectureWords(lectures[0], "transcripts"), { words: 7000, chars: 45000, kind: "transcript" });
});

test("tokens count only what's picked, matching the server", () => {
  const materials = [{ id: "m", usable: true, words: 1000, chars: 6000 }, { id: "x", usable: false, words: 0 }];
  const t = guideTokens({ lectures, recordingIds: ["a"], source: "summaries", materials, materialIds: ["m"],
    base: { input_tokens: 800, output_tokens: 11000, chars_per_token: 3 } });
  assert.equal(t.tokensIn, 800 + 8400 / 3);
  assert.equal(t.tokensOut, 11000);
});

test("lectures since the last exam", () => {
  assert.ok(inRange({ date: "2027-01-20" }, "2027-01-20", "2027-02-17"));
  assert.ok(!inRange({ date: "2027-02-17" }, "2027-01-20", "2027-02-17"));
  assert.ok(inRange({ date: "2026-09-01" }, null, "2027-02-17"));
});

test("status labels", () => {
  assert.equal(guideStatusLabel(null), null);
  assert.equal(guideStatusLabel({ status: "done" }).label, "Ready");
});

test("notes count toward the cost", () => {
  const base = { input_tokens: 0, output_tokens: 0, chars_per_token: 3 };
  const notes = [{ id: "n", words: 100, chars: 600 }, { id: "o", words: 50, chars: 300 }];
  const t = guideTokens({ lectures, recordingIds: [], source: "summaries", materials: [], materialIds: [], notes, noteIds: ["n"], base });
  assert.equal(t.tokensIn, 200);
  assert.equal(t.noteWords, 100);
});
