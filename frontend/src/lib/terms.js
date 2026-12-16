import { useEffect, useState } from "react";
import api from "./api";
import { dayOffOn } from "./lectures";

// Term dates for every term, shared by all pages (fetched once per page load,
// refreshed after a save in Settings).
let cache = null;
let pending = null;
const listeners = new Set();

export function loadTerms(force = false) {
  if (cache && !force) return Promise.resolve(cache);
  if (!pending || force) {
    pending = api.get("/terms").then((r) => {
      cache = r.data;
      listeners.forEach((fn) => fn(cache));
      return cache;
    }).catch(() => cache || []);
  }
  return pending;
}

export function useTerms() {
  const [terms, setTerms] = useState(cache);
  useEffect(() => {
    listeners.add(setTerms);
    loadTerms().then(setTerms);
    return () => listeners.delete(setTerms);
  }, []);
  return terms; // null while loading
}

// Does this class meet on this date as far as its term goes? True when the
// term has no dates set (nothing to go by).
export function inTermOn(klass, terms, isoDate) {
  const term = (terms || []).find((t) => t.name === klass.term);
  if (!term?.start_date || !term?.end_date) return true;
  if (isoDate < term.start_date || isoDate > term.end_date) return false;
  return !dayOffOn(term, isoDate);
}

export const lectureUrl = (classId, isoDate) => `/lectures/${classId}/${isoDate}`;
