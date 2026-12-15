import { createContext, useContext, useEffect, useMemo, useState, useCallback } from "react";
import api from "../lib/api";
import { useAuth } from "./AuthContext";

const DataContext = createContext(null);

const SEASON_ORDER = { winter: 0, spring: 1, summer: 2, fall: 3 };
// Newest semester first: "Fall 2027", "Summer 2027", ... ; anything unparseable goes last.
function termSortKey(term) {
  const m = /(winter|spring|summer|fall)\D*(\d{4})/i.exec(term || "");
  return m ? Number(m[2]) * 10 + SEASON_ORDER[m[1].toLowerCase()] : -1;
}
const FILTER_KEY = "hwt.semesterFilter";

export function DataProvider({ children }) {
  const { user } = useAuth();
  // allClasses / allAssignments hold everything; `classes` and `assignments` below are
  // filtered by the semester picker, so every page follows it automatically.
  const [classes, setClasses] = useState([]);
  const [assignments, setAssignments] = useState([]);
  const [loading, setLoading] = useState(true);
  const [semesterFilter, setSemesterFilterState] = useState(() => localStorage.getItem(FILTER_KEY) || "current");
  const setSemesterFilter = (v) => {
    localStorage.setItem(FILTER_KEY, v);
    setSemesterFilterState(v);
  };

  const loadAll = useCallback(async () => {
    setLoading(true);
    try {
      const [c, a] = await Promise.all([api.get("/classes"), api.get("/assignments")]);
      setClasses(c.data);
      setAssignments(a.data);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    if (user) {
      loadAll();
    } else {
      setClasses([]);
      setAssignments([]);
      setLoading(false);
    }
  }, [user, loadAll]);

  // ---- Classes ----
  const createClass = async (payload) => {
    const res = await api.post("/classes", payload);
    setClasses((prev) => [...prev, res.data]);
    return res.data;
  };

  const updateClass = async (id, payload) => {
    const res = await api.put(`/classes/${id}`, payload);
    setClasses((prev) => prev.map((c) => (c.id === id ? res.data : c)));
    return res.data;
  };

  const deleteClass = async (id) => {
    await api.delete(`/classes/${id}`);
    setClasses((prev) => prev.filter((c) => c.id !== id));
    setAssignments((prev) => prev.filter((a) => a.class_id !== id));
  };

  const setClassArchived = (id, archived) => {
    const c = classes.find((x) => x.id === id);
    return updateClass(id, { ...c, archived });
  };

  const archiveSemester = async (term, archived = true) => {
    await api.post("/classes/archive-term", { term, archived });
    setClasses((prev) => prev.map((c) => (c.term === term ? { ...c, archived } : c)));
  };

  // ---- Semester filter ----
  // "current" = not archived, "all", "archived", or "term:<name>"
  const terms = useMemo(
    () => [...new Set(classes.map((c) => c.term).filter(Boolean))].sort((a, b) => termSortKey(b) - termSortKey(a)),
    [classes]
  );
  const visibleClasses = useMemo(() => {
    if (semesterFilter === "all") return classes;
    if (semesterFilter === "archived") return classes.filter((c) => c.archived);
    if (semesterFilter.startsWith("term:")) return classes.filter((c) => c.term === semesterFilter.slice(5));
    return classes.filter((c) => !c.archived);
  }, [classes, semesterFilter]);
  const visibleAssignments = useMemo(() => {
    const ids = new Set(visibleClasses.map((c) => c.id));
    return assignments.filter((a) => ids.has(a.class_id));
  }, [assignments, visibleClasses]);

  // ---- Assignments ----
  const createAssignment = async (classId, payload) => {
    const res = await api.post(`/assignments/class/${classId}`, payload);
    setAssignments((prev) => [...prev, res.data]);
    return res.data;
  };

  const updateAssignment = async (id, payload) => {
    const res = await api.put(`/assignments/${id}`, payload);
    setAssignments((prev) => prev.map((a) => (a.id === id ? res.data : a)));
    return res.data;
  };

  // ---- Recurring assignments (a "series" shares one series_id) ----
  const createSeries = async (classId, payload, repeat) => {
    const res = await api.post(`/assignments/class/${classId}/series`, { ...payload, repeat });
    setAssignments((prev) => [...prev, ...res.data]);
    return res.data;
  };

  // Copy title/type/time/points/description to the series from `fromDate` on.
  const updateSeries = async (seriesId, fromDate, payload) => {
    const res = await api.put(`/assignments/series/${seriesId}`, payload, { params: { from_date: fromDate } });
    const byId = Object.fromEntries(res.data.map((a) => [a.id, a]));
    setAssignments((prev) => prev.map((a) => byId[a.id] || a));
    return res.data;
  };

  const deleteSeries = async (seriesId, fromDate) => {
    const res = await api.delete(`/assignments/series/${seriesId}`, { params: fromDate ? { from_date: fromDate } : {} });
    const gone = new Set(res.data.deleted);
    setAssignments((prev) => prev.filter((a) => !gone.has(a.id)));
  };

  // Update one assignment in memory only (e.g. its file count after an upload).
  const patchAssignmentLocal = (id, patch) =>
    setAssignments((prev) => prev.map((a) => (a.id === id && Object.keys(patch).some((k) => a[k] !== patch[k]) ? { ...a, ...patch } : a)));

  const deleteAssignment = async (id) => {
    await api.delete(`/assignments/${id}`);
    setAssignments((prev) => prev.filter((a) => a.id !== id));
  };

  // Imports an .xml or .csv file. With a classId every row goes into that class;
  // without one (CSV only) each row names its class and missing classes are created.
  const importXml = async (classId, file) => {
    const form = new FormData();
    form.append("file", file);
    const isCsv = /\.(csv|tsv|txt)$/i.test(file.name) || file.type === "text/csv";
    const url = classId ? `/import/class/${classId}/${isCsv ? "csv" : "xml"}` : "/import/csv";
    const res = await api.post(url, form, {
      headers: { "Content-Type": "multipart/form-data" },
    });
    await loadAll();
    return res.data;
  };

  return (
    <DataContext.Provider
      value={{
        classes: visibleClasses,
        assignments: visibleAssignments,
        allClasses: classes,
        allAssignments: assignments,
        terms,
        semesterFilter,
        setSemesterFilter,
        setClassArchived,
        archiveSemester,
        loading,
        loadAll,
        createClass,
        updateClass,
        deleteClass,
        createAssignment,
        updateAssignment,
        deleteAssignment,
        createSeries,
        updateSeries,
        deleteSeries,
        patchAssignmentLocal,
        importXml,
        importFile: importXml,
      }}
    >
      {children}
    </DataContext.Provider>
  );
}

export function useData() {
  return useContext(DataContext);
}
