// Ready-made templates offered when you don't have any yet.
export const STARTER_TEMPLATES = [
  {
    name: "Lab report",
    type: "project",
    lead_days: 1,
    description: "",
    subtasks: ["Read the lab handout", "Collect and organize data", "Draft methods and results", "Write the discussion", "Proofread and submit"],
  },
  {
    name: "Essay",
    type: "project",
    lead_days: 2,
    description: "",
    subtasks: ["Pick a topic and thesis", "Gather sources", "Outline", "Write a first draft", "Revise", "Check citations and submit"],
  },
  {
    name: "Problem set",
    type: "homework",
    lead_days: 0,
    description: "",
    subtasks: ["Read through every problem", "Do the ones you know", "Get help on the hard ones", "Write up and double-check"],
  },
  {
    name: "Presentation",
    type: "project",
    lead_days: 1,
    description: "",
    subtasks: ["Outline the talk", "Build the slides", "Write speaker notes", "Practice out loud twice"],
  },
  {
    name: "Reading response",
    type: "reading",
    lead_days: 0,
    description: "",
    subtasks: ["Do the reading", "Note two quotes", "Write the response"],
  },
].map((t) => ({ title: "", points: "", due_time: "", ...t, subtasks: t.subtasks.map((title) => ({ title })) }));
