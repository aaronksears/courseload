import { createContext, useContext, useEffect, useMemo, useState, useCallback } from "react";
import api from "../lib/api";
import { useAuth } from "./AuthContext";
import { termSortKey } from "../lib/termStatus";
import { loadTerms } from "../lib/terms";

const DataContext = createContext(null);

const FILTER_KEY = "hwt.semesterFilter";

export function DataProvider({ children }) {
  const { user } = useAuth();
  // allClasses / allAssignments hold everything; `classes` and `assignments` below are
  // filtered by the semester picker, so every page follows it automatically.
  const [classes, setClasses] = useState([]);
  const [assignments, setAssignments] = useState([]);
  const [templates, setTemplates] = useState([]);
  const [todos, setTodos] = useState([]);
  const [loading, setLoading] = useState(true);
  const [semesterFilter, setSemesterFilterState] = useState(() => localStorage.getItem(FILTER_KEY) || "current");
  const setSemesterFilter = (v) => {
    localStorage.setItem(FILTER_KEY, v);
    setSemesterFilterState(v);
  };

  const loadAll = useCallback(async () => {
    setLoading(true);
    try {
      const [c, a, t, td] = await Promise.all([
        api.get("/classes"),
        api.get("/assignments"),
        api.get("/templates").catch(() => ({ data: [] })),
        api.get("/todos").catch(() => null),
      ]);
      setClasses(c.data);
      setAssignments(a.data);
      setTemplates(t.data);
      if (td) setTodos(td.data);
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
      setTemplates([]);
      setTodos([]);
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

  // ---- Terms ----
  // Create, edit or rename a term. A rename (or merge) moves its classes too,
  // and the semester picker follows it.
  const saveTerm = async (name, body) => {
    const { data } = await api.put(`/terms/${encodeURIComponent(name)}`, body);
    const moved = new Set(body.class_ids || []);
    setClasses((prev) => prev.map((c) => (c.term === name || moved.has(c.id) ? { ...c, term: data.name } : c)));
    if (semesterFilter === `term:${name}`) setSemesterFilter(`term:${data.name}`);
    await loadTerms(true);
    return data;
  };
  const deleteTermDates = async (name) => {
    await api.delete(`/terms/${encodeURIComponent(name)}`);
    await loadTerms(true);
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
    const before = assignments.find((a) => a.id === id);
    const res = await api.put(`/assignments/${id}`, payload);
    setAssignments((prev) => prev.map((a) => (a.id === id ? res.data : a)));
    // Tell components/Celebrations.jsx when something just got finished.
    if (before && before.status !== "done" && res.data.status === "done") {
      const after = assignments.map((a) => (a.id === id ? res.data : a));
      window.dispatchEvent(new CustomEvent("courseload:finished", { detail: { assignment: res.data, assignments: after } }));
    }
    // Finishing a study session moves its exam's progress, so fetch the exam again.
    if (res.data.study_for_id && "status" in payload) {
      const parent = await api.get(`/assignments/${res.data.study_for_id}`);
      setAssignments((prev) => prev.map((a) => (a.id === parent.data.id ? parent.data : a)));
    }
    return res.data;
  };

  // Merge a { assignments, deleted } answer: replace known rows, add new ones, drop deleted ones.
  const mergeChanged = ({ assignments: changed = [], deleted = [] }) => {
    const gone = new Set(deleted);
    const byId = Object.fromEntries(changed.map((a) => [a.id, a]));
    setAssignments((prev) => {
      const kept = prev.filter((a) => !gone.has(a.id)).map((a) => byId[a.id] || a);
      const known = new Set(kept.map((a) => a.id));
      return [...kept, ...changed.filter((a) => !known.has(a.id))];
    });
  };

  // ---- To-dos (outside school, never part of a class or its progress) ----
  const createTodo = async (payload) => {
    const res = await api.post("/todos", payload);
    setTodos((prev) => [...prev, res.data]);
  };
  const updateTodo = async (id, patch) => {
    const res = await api.put(`/todos/${id}`, patch);
    setTodos((prev) => prev.map((t) => (t.id === id ? res.data : t)));
  };
  const deleteTodo = async (id) => {
    await api.delete(`/todos/${id}`);
    setTodos((prev) => prev.filter((t) => t.id !== id));
  };

  // ---- Study plans ----
  const previewStudyPlan = async (examId, plan) => (await api.post(`/assignments/${examId}/study-plan/preview`, plan)).data;
  const saveStudyPlan = async (examId, plan) => {
    const res = await api.post(`/assignments/${examId}/study-plan`, plan);
    mergeChanged(res.data);
    return res.data;
  };
  const respreadStudyPlan = async (examId, opts) => {
    const res = await api.post(`/assignments/${examId}/study-plan/respread`, opts);
    mergeChanged(res.data);
    return res.data;
  };

  // ---- Checklist items (each call returns the whole assignment with its new progress) ----
  const replaceAssignment = (a) => setAssignments((prev) => prev.map((x) => (x.id === a.id ? a : x)));

  const addSubtask = async (assignmentId, title) => {
    const res = await api.post(`/assignments/${assignmentId}/subtasks`, { title });
    replaceAssignment(res.data);
    return res.data;
  };

  const updateSubtask = async (assignmentId, subtaskId, patch) => {
    // Tick right away; the server's answer brings the new progress.
    setAssignments((prev) =>
      prev.map((a) =>
        a.id === assignmentId ? { ...a, subtasks: a.subtasks.map((s) => (s.id === subtaskId ? { ...s, ...patch } : s)) } : a
      )
    );
    const res = await api.put(`/subtasks/${subtaskId}`, patch);
    replaceAssignment(res.data);
    return res.data;
  };

  const deleteSubtask = async (assignmentId, subtaskId) => {
    const res = await api.delete(`/subtasks/${subtaskId}`);
    replaceAssignment(res.data);
  };

  const reorderSubtasks = async (assignmentId, ids) => {
    const res = await api.put(`/assignments/${assignmentId}/subtasks/order`, { ids });
    replaceAssignment(res.data);
  };

  // ---- Recurring assignments (a "series" shares one series_id) ----
  const createSeries = async (classId, payload, repeat, templateId = null) => {
    const res = await api.post(`/assignments/class/${classId}/series`, { ...payload, repeat, template_id: templateId });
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

  // ---- Assignment templates ----
  const sortByName = (list) => [...list].sort((a, b) => a.name.localeCompare(b.name));
  const createTemplate = async (payload) => {
    const res = await api.post("/templates", payload);
    setTemplates((prev) => sortByName([...prev, res.data]));
    return res.data;
  };
  const updateTemplate = async (id, payload) => {
    const res = await api.put(`/templates/${id}`, payload);
    setTemplates((prev) => sortByName(prev.map((t) => (t.id === id ? res.data : t))));
    return res.data;
  };
  const deleteTemplate = async (id) => {
    await api.delete(`/templates/${id}`);
    setTemplates((prev) => prev.filter((t) => t.id !== id));
  };
  // Creates the assignment the template way (the server adds the template's subtasks).
  const applyTemplate = async (templateId, classId, payload) => {
    const res = await api.post(`/templates/${templateId}/apply`, { ...payload, class_id: classId });
    setAssignments((prev) => [...prev, res.data]);
    return res.data;
  };

  // Update one assignment in memory only (e.g. its file count after an upload).
  const patchAssignmentLocal = (id, patch) =>
    setAssignments((prev) => prev.map((a) => (a.id === id && Object.keys(patch).some((k) => a[k] !== patch[k]) ? { ...a, ...patch } : a)));

  // withSessions: an exam's study sessions go too (otherwise they stay as ordinary items).
  const deleteAssignment = async (id, { withSessions = false } = {}) => {
    const res = await api.delete(`/assignments/${id}`, { params: withSessions ? { with_sessions: true } : {} });
    const gone = new Set(res.data.deleted || [id]);
    setAssignments((prev) =>
      prev
        .filter((a) => !gone.has(a.id))
        .map((a) => (res.data.parent && a.id === res.data.parent.id ? res.data.parent : a.study_for_id === id ? { ...a, study_for_id: null } : a))
    );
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
        saveTerm,
        deleteTermDates,
        loading,
        loadAll,
        createClass,
        updateClass,
        deleteClass,
        createAssignment,
        updateAssignment,
        deleteAssignment,
        createSeries,
        todos,
        createTodo,
        updateTodo,
        deleteTodo,
        templates,
        createTemplate,
        updateTemplate,
        deleteTemplate,
        applyTemplate,
        updateSeries,
        deleteSeries,
        patchAssignmentLocal,
        previewStudyPlan,
        saveStudyPlan,
        respreadStudyPlan,
        addSubtask,
        updateSubtask,
        deleteSubtask,
        reorderSubtasks,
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
