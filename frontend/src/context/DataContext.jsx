import { createContext, useContext, useEffect, useMemo, useRef, useState, useCallback } from "react";
import api from "../lib/api";
import { useAuth } from "./AuthContext";
import { termSortKey } from "../lib/termStatus";
import { loadTerms } from "../lib/terms";
import { makeSaver, undoPatch } from "../lib/saving";
import { showToast, TOAST_MS } from "../lib/toast";
import { STATUS } from "../lib/constants";

const DataContext = createContext(null);

const FILTER_KEY = "hwt.semesterFilter";

// State whose newest value can be read at any time, so quick clicks build on each other.
function useLatest(initial) {
  const [value, setValue] = useState(initial);
  const latest = useRef(initial);
  const set = useCallback((next) => {
    latest.current = typeof next === "function" ? next(latest.current) : next;
    setValue(latest.current);
  }, []);
  return [value, set, latest];
}
const replaceIn = (set) => (id, item) => set((prev) => prev.map((x) => (x.id === id ? item : x)));

export function DataProvider({ children }) {
  const { user } = useAuth();
  // allClasses / allAssignments hold everything; `classes` and `assignments` below are
  // filtered by the semester picker, so every page follows it automatically.
  const [classes, setClasses] = useState([]);
  const [assignments, setAssignments, latestAssignments] = useLatest([]);
  const [templates, setTemplates] = useState([]);
  const [todos, setTodos, latestTodos] = useLatest([]);
  const [loading, setLoading] = useState(true);
  const [loaded, setLoaded] = useState(false); // the classes have arrived at least once
  const [loadError, setLoadError] = useState(false);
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
      setLoaded(true);
      setLoadError(false);
    } catch (e) {
      setLoadError(true);
      throw e;
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    if (user) {
      loadAll().catch(() => {}); // components/LoadState.jsx says so
    } else {
      setClasses([]);
      setAssignments([]);
      setTemplates([]);
      setTodos([]);
      setLoaded(false);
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

  const saveAssignment = useRef(null);
  saveAssignment.current ||= makeSaver({
    read: (id) => latestAssignments.current.find((a) => a.id === id),
    write: replaceIn(setAssignments),
    send: async (id, patch) => (await api.put(`/assignments/${id}`, patch)).data,
  });

  // Throws if it can't be saved, for forms that show the problem themselves.
  const updateAssignment = async (id, payload) => {
    const { item, before } = await saveAssignment.current(id, payload);
    // Tell components/Celebrations.jsx when something just got finished.
    if (before && before.status !== "done" && item.status === "done") {
      window.dispatchEvent(new CustomEvent("courseload:finished", { detail: { assignment: item, assignments: latestAssignments.current } }));
    }
    // Finishing a study session moves its exam's progress, so fetch the exam again.
    if (item.study_for_id && "status" in payload) {
      await api.get(`/assignments/${item.study_for_id}`).then((r) => replaceIn(setAssignments)(r.data.id, r.data)).catch(() => {});
    }
    return item;
  };

  // For clicks and drags: never throws. A failed save says so and offers another try,
  // and a new status can be undone, checklist and all.
  const undoing = useRef(null); // { id, before, until }: clicks in a row go back to where they started
  const changeAssignment = async (id, patch) => {
    const before = latestAssignments.current.find((a) => a.id === id);
    if (!before) return false;
    if ("status" in patch && patch.status !== before.status) {
      const last = undoing.current;
      const start = last?.id === id && Date.now() < last.until ? last.before : before;
      undoing.current = { id, before: start, until: Date.now() + TOAST_MS };
      showToast({
        text: `${before.title}: ${STATUS[patch.status].label.toLowerCase()}`,
        action: {
          label: "Undo",
          run: () => {
            undoing.current = null;
            saveOrSay(id, undoPatch(start), before.title);
          },
        },
      });
    }
    return saveOrSay(id, patch, before.title);
  };
  const saveOrSay = async (id, patch, title) => {
    try {
      await updateAssignment(id, patch);
      return true;
    } catch {
      undoing.current = null;
      couldNotSave(title, () => saveOrSay(id, patch, title));
      return false;
    }
  };
  const couldNotSave = (title, again) =>
    showToast({ error: true, text: `Couldn't save "${title}"`, action: { label: "Try again", run: again } });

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
  const saveTodo = useRef(null);
  saveTodo.current ||= makeSaver({
    read: (id) => latestTodos.current.find((t) => t.id === id),
    write: replaceIn(setTodos),
    send: async (id, patch) => (await api.put(`/todos/${id}`, patch)).data,
  });
  const updateTodo = (id, patch) => saveTodo.current(id, patch);
  // For drags, which have nowhere of their own to show a problem.
  const moveTodo = (id, date) =>
    updateTodo(id, { date }).catch(() => couldNotSave(latestTodos.current.find((t) => t.id === id)?.title, () => moveTodo(id, date)));
  const deleteTodo = async (id) => {
    const { title, date, status } = latestTodos.current.find((t) => t.id === id);
    await api.delete(`/todos/${id}`);
    setTodos((prev) => prev.filter((t) => t.id !== id));
    const restore = () => createTodo({ title, date, status }).catch(() => couldNotSave(title, restore));
    showToast({ text: `Deleted "${title}"`, action: { label: "Undo", run: restore } });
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
    const old = latestAssignments.current.find((a) => a.id === assignmentId).subtasks.find((s) => s.id === subtaskId);
    setAssignments((prev) =>
      prev.map((a) =>
        a.id === assignmentId ? { ...a, subtasks: a.subtasks.map((s) => (s.id === subtaskId ? { ...s, ...patch } : s)) } : a
      )
    );
    try {
      const res = await api.put(`/subtasks/${subtaskId}`, patch);
      replaceAssignment(res.data);
      return res.data;
    } catch {
      setAssignments((prev) =>
        prev.map((a) => (a.id === assignmentId ? { ...a, subtasks: a.subtasks.map((s) => (s.id === subtaskId ? old : s)) } : a))
      );
      couldNotSave(old.title, () => updateSubtask(assignmentId, subtaskId, patch));
    }
  };

  const deleteSubtask = async (assignmentId, subtaskId) => {
    try {
      const res = await api.delete(`/subtasks/${subtaskId}`);
      replaceAssignment(res.data);
    } catch {
      showToast({ error: true, text: "Couldn't delete that step", action: { label: "Try again", run: () => deleteSubtask(assignmentId, subtaskId) } });
    }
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
        loaded,
        loadError,
        loadAll,
        createClass,
        updateClass,
        deleteClass,
        createAssignment,
        updateAssignment,
        changeAssignment,
        deleteAssignment,
        createSeries,
        todos,
        createTodo,
        updateTodo,
        moveTodo,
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
