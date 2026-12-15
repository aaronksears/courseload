// A "done" assignment always counts as 100%, otherwise use the saved 0-100 progress.
export function effectiveProgress(a) {
  if (!a) return 0;
  if (a.status === "done") return 100;
  const p = Number(a.progress) || 0;
  return Math.max(0, Math.min(100, Math.round(p)));
}

// Average progress across a list of assignments, rounded to a whole percent.
export function averageProgress(list) {
  if (!list || list.length === 0) return 0;
  const total = list.reduce((sum, a) => sum + effectiveProgress(a), 0);
  return Math.round(total / list.length);
}
