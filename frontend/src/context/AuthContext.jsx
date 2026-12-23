import { createContext, useContext, useEffect, useState, useCallback } from "react";
import api from "../lib/api";
import { clearOfflineData } from "../lib/pwa";
import { androidSend } from "../lib/androidApp";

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

  // The owner's window can stay open for days, so look for new account requests when it comes back to the front.
  const isAdmin = user?.is_admin;
  useEffect(() => {
    if (!isAdmin) return undefined;
    let last = Date.now();
    const check = () => {
      if (document.visibilityState !== "visible" || Date.now() - last < 60_000) return;
      last = Date.now();
      api.get("/auth/me").then((r) => setUser(r.data)).catch(() => {});
    };
    window.addEventListener("focus", check);
    document.addEventListener("visibilitychange", check);
    return () => {
      window.removeEventListener("focus", check);
      document.removeEventListener("visibilitychange", check);
    };
  }, [isAdmin]);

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
    androidSend("signedOut");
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
