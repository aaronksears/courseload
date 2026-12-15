import { createContext, useContext, useEffect, useState, useCallback } from "react";
import api from "../lib/api";
import { useAuth } from "./AuthContext";

const DataContext = createContext(null);

export function DataProvider({ children }) {
  const { user } = useAuth();
  const [classes, setClasses] = useState([]);
  const [assignments, setAssignments] = useState([]);
  const [loading, setLoading] = useState(true);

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

  const deleteAssignment = async (id) => {
    await api.delete(`/assignments/${id}`);
    setAssignments((prev) => prev.filter((a) => a.id !== id));
  };

  const importXml = async (classId, file) => {
    const form = new FormData();
    form.append("file", file);
    const res = await api.post(`/import/class/${classId}/xml`, form, {
      headers: { "Content-Type": "multipart/form-data" },
    });
    await loadAll();
    return res.data;
  };

  return (
    <DataContext.Provider
      value={{
        classes,
        assignments,
        loading,
        loadAll,
        createClass,
        updateClass,
        deleteClass,
        createAssignment,
        updateAssignment,
        deleteAssignment,
        importXml,
      }}
    >
      {children}
    </DataContext.Provider>
  );
}

export function useData() {
  return useContext(DataContext);
}
