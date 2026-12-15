// How heavy an assignment is, for the workload heatmap. An exam or project
// counts as three ordinary homeworks; a reading a bit less than one.
export const TYPE_WEIGHT = { exam: 3, project: 3, quiz: 1.5, homework: 1, reading: 0.75, other: 1 };
export const weightOf = (a) => TYPE_WEIGHT[a.type] ?? 1;

// 0 = nothing, 1..4 = light to heavy, relative to the busiest day/week shown.
export function levelOf(value, max) {
  if (!value || !max) return 0;
  const r = value / max;
  return r > 0.75 ? 4 : r > 0.5 ? 3 : r > 0.25 ? 2 : 1;
}
// Sequential scale: one hue (the palette accent), light to dark.
export const LEVEL_ALPHA = [0, 0.18, 0.4, 0.65, 0.92];
