import { useEffect, useMemo, useState } from "react";
import api from "./api";

// Who's in the family and what each person shares; fetched once, and again when sharing changes.
let cache = null;
let chosen = "me"; // kept while you move between Day and Week
const listeners = new Set();

export const loadPeople = () => api.get("/schedule/people").then((r) => {
  cache = r.data;
  listeners.forEach((fn) => fn(cache));
  return cache;
}).catch(() => cache || []);

export function usePeople() {
  const [people, setPeople] = useState(cache || []);
  useEffect(() => {
    listeners.add(setPeople);
    loadPeople();
    return () => listeners.delete(setPeople);
  }, []);
  return people;
}

// Whose schedule is on screen: "me", one person's id, or "all".
export function useWho() {
  const people = usePeople();
  const others = useMemo(() => people.filter((p) => !p.me && (p.classes || p.week || p.day)), [people]);
  const [who, setWho] = useState(chosen);
  const valid = who === "me" || (who === "all" ? others.length > 0 : others.some((p) => p.id === who));
  const shown = valid ? who : "me";
  return {
    others,
    who: shown,
    setWho: (w) => { chosen = w; setWho(w); },
    ids: shown === "all" ? [people.find((p) => p.me)?.id, ...others.map((p) => p.id)] : [shown],
  };
}

// Schedules for one or more people. Loads again when you come back to the page, since theirs may have changed.
export function useSchedules({ ids, view, start, end }) {
  const [state, setState] = useState({ data: null, error: "" });
  const key = `${ids.join()}|${view}|${start}|${end}`;
  useEffect(() => {
    let live = true;
    const load = () => Promise.all(ids.map((person) => api.get("/schedule", { params: { person, view, start, end } }).then((r) => r.data)))
      .then((data) => live && setState({ key, data, error: "" }))
      .catch((e) => {
        if (!live) return;
        if (e?.response?.status === 404) loadPeople(); // they left the family
        setState((s) => ({ key, data: s.key === key ? s.data : null, error: "Couldn't load this schedule. Check your connection." }));
      });
    load();
    const back = () => document.visibilityState === "visible" && load();
    document.addEventListener("visibilitychange", back);
    window.addEventListener("focus", back); // from another window, with this one in view all along
    return () => {
      live = false;
      document.removeEventListener("visibilitychange", back);
      window.removeEventListener("focus", back);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);
  return state.key === key ? state : { data: null, error: "" };
}

// Your own calendar events, as { "2027-01-14": [event, ...] }. Loads again when you come back to the page.
export function useMyEvents(start, end = start) {
  const [days, setDays] = useState({});
  useEffect(() => {
    let live = true;
    const load = () => api.get("/schedule", { params: { view: "week", start, end } })
      .then((r) => live && setDays(Object.fromEntries(r.data.days.map((d) => [d.date, d.events]))))
      .catch(() => {});
    load();
    const back = () => document.visibilityState === "visible" && load();
    document.addEventListener("visibilitychange", back);
    window.addEventListener("focus", back); // from another window, with this one in view all along
    return () => {
      live = false;
      document.removeEventListener("visibilitychange", back);
      window.removeEventListener("focus", back);
    };
  }, [start, end]);
  return days;
}
