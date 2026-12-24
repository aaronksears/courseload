// The to-do list's order, tested in tests/todos.test.mjs. The iPhone app has the same rules (Todos.swift).
const byDate = (a, b) => (a.date || "9999").localeCompare(b.date || "9999"); // undated ones last

export const openTodos = (todos) => todos.filter((t) => t.status !== "done").sort(byDate);
export const doneTodos = (todos) => todos.filter((t) => t.status === "done").sort((a, b) => (b.date || "").localeCompare(a.date || ""));
// One day's, finished ones at the end.
export const todosOn = (todos, iso) => todos.filter((t) => t.date === iso).sort((a, b) => (a.status === "done") - (b.status === "done"));
// Unfinished ones that aren't on the days shown: other weeks, and any time.
export const otherTodos = (todos, isos) => openTodos(todos).filter((t) => !isos.includes(t.date));
// In the weekly planner, to-dos and assignments drag side by side, so a to-do's drag id is marked.
export const dragId = (t) => `todo:${t.id}`;
export const draggedTodo = (todos, id) => todos.find((t) => dragId(t) === id);
export const isLate = (t, today) => !!t.date && t.date < today && t.status !== "done";
