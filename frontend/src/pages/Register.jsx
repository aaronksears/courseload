import { useEffect, useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import Logo from "../components/Logo";
import api from "../lib/api";
import { APP_NAME } from "../lib/constants";
import { useAuth } from "../context/AuthContext";

export default function Register() {
  const { register } = useAuth();
  const navigate = useNavigate();
  const [name, setName] = useState("");
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  const [needsApproval, setNeedsApproval] = useState(false);
  const [sent, setSent] = useState(false);

  useEffect(() => {
    api.get("/auth/registration").then((r) => setNeedsApproval(r.data.open === false)).catch(() => {});
  }, []);

  const submit = async (e) => {
    e.preventDefault();
    setBusy(true);
    setError("");
    try {
      if (needsApproval) {
        await api.post("/auth/request", { username, name, password });
        setSent(true);
      } else {
        await register(username, name, password);
        navigate("/");
      }
    } catch (err) {
      setError(err?.response?.data?.detail || needsApproval ? "Could not send the request." : "Could not create account.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="flex min-h-screen items-center justify-center px-4 py-10">
      <div className="w-full max-w-sm">
        <div className="mb-8 flex flex-col items-center gap-3 text-center">
          <Logo size={64} />
          <p className="eyebrow">{APP_NAME}</p>
          <h1 className="font-display text-4xl text-ink">{sent ? "Request sent" : needsApproval ? "Request an account" : "Create your account"}</h1>
        </div>

        {sent ? (
          <div className="card sheen space-y-2 p-6 text-center text-sm text-ink/70 sm:p-7">
            <p>The owner of this CourseLoad has to approve your account first.</p>
            <p>After that, log in as <strong className="font-semibold text-ink">{username.trim().toLowerCase()}</strong> with the password you just chose.</p>
          </div>
        ) : (
          <form onSubmit={submit} className="card sheen space-y-4 p-6 sm:p-7">
            <div>
              <label className="label">Your name</label>
              <input className="input" value={name} onChange={(e) => setName(e.target.value)} placeholder="Aaron Sears" autoFocus />
            </div>
            <div>
              <label className="label">Username</label>
              <input className="input" value={username} onChange={(e) => setUsername(e.target.value)} placeholder="aaron" />
            </div>
            <div>
              <label className="label">Password</label>
              <input type="password" className="input" value={password} onChange={(e) => setPassword(e.target.value)} placeholder="At least 8 characters" />
            </div>
            {needsApproval && <p className="text-sm text-ink/60">The owner of this CourseLoad approves each new account.</p>}
            {error && <p className="alert-error">{error}</p>}
            <button type="submit" disabled={busy} className="btn-primary w-full justify-center">
              {needsApproval ? (busy ? "Sending…" : "Send request") : busy ? "Creating…" : "Create account"}
            </button>
          </form>
        )}

        <p className="mt-5 text-center text-sm text-ink/50">
          Already have one?{" "}
          <Link to="/login" className="font-semibold text-accent hover:underline">
            Log in
          </Link>
        </p>
      </div>
    </div>
  );
}
