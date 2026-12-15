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

// Patch for a new progress value that keeps status in step:
// 100% means done, anything above 0% means started, 0% after done resets it.
export function progressPatch(assignment, value) {
  const progress = Number(value);
  const patch = { progress };
  if (progress === 100) patch.status = "done";
  else if (progress > 0 && assignment.status !== "in_progress") patch.status = "in_progress";
  else if (progress === 0 && assignment.status === "done") patch.status = "not_started";
  return patch;
}
