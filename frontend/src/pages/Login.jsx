import { useEffect, useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import Logo from "../components/Logo";
import api from "../lib/api";
import { APP_NAME } from "../lib/constants";
import { useAuth } from "../context/AuthContext";
import { androidSend, inAndroidApp } from "../lib/androidApp";

export default function Login() {
  const { login } = useAuth();
  const navigate = useNavigate();
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  const [canRegister, setCanRegister] = useState(null); // null until the server says

  useEffect(() => {
    api.get("/auth/registration").then((r) => setCanRegister(r.data.open === true)).catch(() => {});
  }, []);

  // The Android app has its own sign-in screen, which also signs in the recorder.
  useEffect(() => { androidSend("needSignIn"); }, []);

  const submit = async (e) => {
    e.preventDefault();
    setBusy(true);
    setError("");
    try {
      await login(username, password);
      navigate("/");
    } catch (err) {
      setError(err?.response?.data?.detail || "Could not log in.");
    } finally {
      setBusy(false);
    }
  };

  if (inAndroidApp()) return null;

  return (
    <div className="flex min-h-screen items-center justify-center px-4 py-10">
      <div className="w-full max-w-sm">
        <div className="mb-8 flex flex-col items-center gap-3 text-center">
          <Logo size={64} />
          <p className="eyebrow">{APP_NAME}</p>
          <h1 className="font-display text-4xl text-ink">Welcome back</h1>
        </div>

        <form onSubmit={submit} className="card sheen space-y-4 p-6 sm:p-7">
          <div>
            <label className="label">Username</label>
            <input className="input" value={username} onChange={(e) => setUsername(e.target.value)} autoFocus />
          </div>
          <div>
            <label className="label">Password</label>
            <input type="password" className="input" value={password} onChange={(e) => setPassword(e.target.value)} />
          </div>
          {error && <p className="alert-error">{error}</p>}
          <button type="submit" disabled={busy} className="btn-primary w-full justify-center">
            {busy ? "Logging in…" : "Log in"}
          </button>
        </form>

        {canRegister !== null && (
          <div className="mt-6 space-y-2 text-center">
            <p className="text-sm text-ink/50">New here?</p>
            <Link to="/register" className="btn-ghost w-full justify-center">
              {canRegister ? "Create an account" : "Request an account"}
            </Link>
          </div>
        )}
      </div>
    </div>
  );
}
