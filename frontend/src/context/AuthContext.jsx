import { createContext, useContext, useEffect, useState, useCallback } from "react";
import api from "../lib/api";
import { clearOfflineData } from "../lib/pwa";

const AuthContext = createContext(null);

export function AuthProvider({ children }) {
  const [user, setUser] = useState(null);
  const [loading, setLoading] = useState(true);

  const refresh = useCallback(async () => {
    try {
      const res = await api.get("/auth/me");
      setUser(res.data);
    } catch {
      setUser(null);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    refresh();
  }, [refresh]);

  const login = async (username, password) => {
    const res = await api.post("/auth/login", { username, password });
    setUser(res.data);
  };

  const register = async (username, name, password) => {
    const res = await api.post("/auth/register", { username, name, password });
    setUser(res.data);
  };

  const logout = async () => {
    await api.post("/auth/logout");
    clearOfflineData();
    setUser(null);
  };

  return (
    <AuthContext.Provider value={{ user, loading, login, register, logout, refresh }}>
      {children}
    </AuthContext.Provider>
  );
}

export function useAuth() {
  return useContext(AuthContext);
}
