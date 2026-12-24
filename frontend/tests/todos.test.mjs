import test from "node:test";
import assert from "node:assert/strict";
import { doneTodos, dragId, draggedTodo, isLate, openTodos, otherTodos, todosOn } from "../src/lib/todos.js";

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

test("the tray holds unfinished ones from outside the days shown", () => {
  const list = [t("a", null), t("b", "2027-01-06"), t("c", "2026-12-20"), t("d", "2026-12-20", "done"), t("e", "2027-02-01")];
  assert.equal(ids(otherTodos(list, ["2027-01-05", "2027-01-06"])), "cea");
});

test("a drag id finds its to-do, and never an assignment's", () => {
  const list = [t("a", null), t("b", null)];
  assert.equal(draggedTodo(list, dragId(list[1])), list[1]);
  assert.equal(draggedTodo(list, "b"), undefined);
});

test("only unfinished ones from before today are late", () => {
  const today = "2027-01-06";
  assert.deepEqual([t("a", "2027-01-05"), t("b", "2027-01-05", "done"), t("c", today), t("d", null)].map((x) => isLate(x, today)), [true, false, false, false]);
});
