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

// The desktop's tabs, and the cards and phone pages each one holds.
export const DESKTOP_TABS = ["semesters", "assignments", "recordings", "claude", "appearance", "general", "account", "server"];
const DESKTOP_CARDS = {
  terms: "semesters", "semester-export": "semesters", templates: "assignments", calendars: "assignments",
  storage: "recordings", "mac-app": "recordings", obsidian: "recordings",
  "claude-model": "claude", "claude-instructions": "claude",
  digest: "general", shortcuts: "general", app: "general", people: "account", updates: "server", "mac-updates": "server",
};

export const isSettingsCard = (hash) => (hash || "").replace(/^#/, "") in DESKTOP_CARDS;

// `shown` leaves out tabs this person has nothing in.
export function settingsTab(hash, shown = DESKTOP_TABS) {
  const id = (hash || "").replace(/^#/, "");
  const tab = DESKTOP_CARDS[id] || id;
  return shown.includes(tab) ? tab : shown[0];
}
