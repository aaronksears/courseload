// Turns what someone typed for a course site into a safe link, or null.
// "canvas.school.edu/courses/12" becomes "https://canvas.school.edu/courses/12".
export function siteHref(raw) {
  const value = (raw || "").trim();
  if (!value) return null;
  const withScheme = /^[a-z][a-z0-9+.-]*:/i.test(value) ? value : `https://${value}`;
  try {
    const url = new URL(withScheme);
    return url.protocol === "http:" || url.protocol === "https:" ? url.href : null;
  } catch {
    return null;
  }
}
