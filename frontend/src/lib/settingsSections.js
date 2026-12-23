// Which page of the touch Settings menu a link opens. Links written for the desktop's
// tabs and cards (/settings#terms, /settings#semester-export) work on phones too.
const SECTIONS = ["semesters", "assignments", "calendars", "recordings", "claude", "appearance", "digest", "app", "people", "account", "server"];
const CARDS = {
  terms: "semesters", "semester-export": "semesters", templates: "assignments", storage: "recordings",
  "claude-model": "claude", "claude-instructions": "claude", shortcuts: "appearance", "android-app": "app",
  updates: "server",
};

export function settingsSection(hash) {
  const id = (hash || "").replace(/^#/, "");
  return SECTIONS.includes(id) ? id : CARDS[id] || null;
}
