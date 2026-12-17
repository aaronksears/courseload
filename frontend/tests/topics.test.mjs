import test from "node:test";
import assert from "node:assert/strict";
import { buildGraph, emphasisLabel, filterTopics, graphBounds, layoutGraph, levelLabel, neighborhood, sortTopics } from "../src/lib/topics.js";

const overview = {
  topics: [
    { id: "a", name: "Mitosis", level: 100, score: 9, exam: true, first: "2027-01-06", description: "Cell division" },
    { id: "b", name: "Cytokinesis", level: 40, score: 4, exam: false, first: "2027-01-08", description: "" },
    { id: "c", name: "Osmosis", level: 10, score: 1, exam: false, first: "2027-01-04", description: "Water moving" },
  ],
  links: [{ a: "a", b: "b", how: "follows", count: 2 }, { a: "a", b: "zzz", how: "", count: 1 }],
  lectures: [{ id: "r1", title: "Division", date: "2027-01-08", topic_ids: ["a", "b"] }],
};

test("emphasis words", () => {
  assert.equal(emphasisLabel(5), "Stressed hard");
  assert.equal(emphasisLabel(0), "Mentioned in passing");
  assert.equal(levelLabel(100), "Study first");
  assert.equal(levelLabel(10), "Minor");
});

test("sorting and filtering topics", () => {
  assert.deepEqual(sortTopics(overview.topics, "emphasis").map((t) => t.id), ["a", "b", "c"]);
  assert.deepEqual(sortTopics(overview.topics, "az").map((t) => t.id), ["b", "a", "c"]);
  assert.deepEqual(sortTopics(overview.topics, "first").map((t) => t.id), ["c", "a", "b"]);
  assert.deepEqual(filterTopics(overview.topics, "water").map((t) => t.id), ["c"]);
});

test("the graph drops links to missing topics and can add lectures", () => {
  const g = buildGraph(overview);
  assert.equal(g.nodes.length, 3);
  assert.equal(g.edges.length, 1);
  const withLec = buildGraph(overview, { withLectures: true });
  assert.equal(withLec.nodes.length, 4);
  assert.equal(withLec.edges.length, 3);
  assert.deepEqual([...neighborhood(withLec.edges, "b")].sort(), ["a", "b", "lec:r1"]);
});

test("layout is stable, linked topics sit closer than unlinked ones", () => {
  const g = buildGraph(overview);
  const one = layoutGraph(g, { seed: "x" });
  const two = layoutGraph(g, { seed: "x" });
  assert.deepEqual(one.nodes.map((n) => [n.x, n.y]), two.nodes.map((n) => [n.x, n.y]));
  const [a, b, c] = one.nodes;
  const dist = (p, q) => Math.hypot(p.x - q.x, p.y - q.y);
  assert.ok(dist(a, b) < dist(a, c));
  for (const n of one.nodes) assert.ok(Number.isFinite(n.x) && Number.isFinite(n.y));
  const box = graphBounds(one.nodes);
  assert.ok(box.w > 0 && box.h > 0);
});
