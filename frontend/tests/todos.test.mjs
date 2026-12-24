import test from "node:test";
import assert from "node:assert/strict";
import { doneTodos, isLate, openTodos, todosOn } from "../src/lib/todos.js";

const t = (id, date, status = "not_started") => ({ id, date, status });
const ids = (list) => list.map((x) => x.id).join("");

test("open ones go by date, with undated ones last", () => {
  const list = [t("a", null), t("b", "2027-01-08"), t("c", "2027-01-06", "in_progress"), t("d", "2027-01-05", "done"), t("e", null)];
  assert.equal(ids(openTodos(list)), "cbae");
  assert.equal(ids(doneTodos(list)), "d");
  assert.equal(ids(list), "abcde"); // the list itself isn't reordered
});

test("a day shows its own, finished ones last", () => {
  const list = [t("a", "2027-01-06", "done"), t("b", "2027-01-06"), t("c", "2027-01-07"), t("d", null)];
  assert.equal(ids(todosOn(list, "2027-01-06")), "ba");
});

test("only unfinished ones from before today are late", () => {
  const today = "2027-01-06";
  assert.deepEqual([t("a", "2027-01-05"), t("b", "2027-01-05", "done"), t("c", today), t("d", null)].map((x) => isLate(x, today)), [true, false, false, false]);
});
