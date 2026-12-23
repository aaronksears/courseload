import { useEffect, useState } from "react";
import { Check, HeartHandshake, UserPlus, X } from "lucide-react";
import { useAuth } from "../context/AuthContext";
import api from "../lib/api";
import { formatCost } from "../lib/usage";
import { loadPeople } from "../lib/useSchedule";
import SharingSwitches from "./SharingSwitches";

const problem = (err, fallback) => err?.response?.data?.detail || fallback;

// Settings: people asking for an account (the app's owner only) and the family group.
export default function PeopleCard() {
  const { user, refresh } = useAuth();
  const [family, setFamily] = useState(null);
  const load = () => api.get("/family").then((r) => setFamily(r.data)).catch(() => {});
  useEffect(() => { load(); }, []);
  return (
    <div id="people" className="scroll-mt-24 space-y-6">
      {user?.is_admin && <RequestsCard onDone={() => { load(); refresh(); }} />}
      {family && (family.can_invite || family.membership || family.members.length > 0) && (
        <FamilyCard family={family} onChange={(f) => { setFamily(f); refresh(); }} />
      )}
    </div>
  );
}

function RequestsCard({ onDone }) {
  const [requests, setRequests] = useState(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  useEffect(() => { api.get("/auth/requests").then((r) => setRequests(r.data)).catch(() => setRequests([])); }, []);
  const act = async (send) => {
    setBusy(true);
    setError("");
    try {
      setRequests((await send()).data);
      onDone();
    } catch (err) {
      setError(problem(err, "That didn't work. Try again."));
    } finally {
      setBusy(false);
    }
  };
  if (!requests) return null;
  return (
    <div className="card space-y-4 p-6">
      <div>
        <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink"><UserPlus size={17} /> Account requests</h2>
        <p className="text-sm text-ink/60">
          {requests.length ? "Approve only people you know. They can't see anything until you do."
            : "Nobody is waiting. Anyone can ask from the sign-in page, and they show up here for you to approve."}
        </p>
      </div>
      {error && <p className="alert-error">{error}</p>}
      {requests.length > 0 && (
        <ul className="divide-y divide-line rounded-xl border border-line">
          {requests.map((r) => <Request key={r.id} r={r} busy={busy} act={act} />)}
        </ul>
      )}
    </div>
  );
}

function Request({ r, busy, act }) {
  const [family, setFamily] = useState(false);
  return (
    <li className="space-y-3 px-4 py-3">
      <div>
        <p className="break-words font-semibold text-ink">{r.name}</p>
        <p className="break-words text-sm text-ink/60">@{r.username} · asked {new Date(r.created_at + "Z").toLocaleString([], { dateStyle: "medium", timeStyle: "short" })}</p>
        {r.taken && <p className="mt-1 text-sm text-danger">That username is already in use. Decline this and ask them to pick another.</p>}
        {!r.taken && r.repeated && <p className="mt-1 text-sm text-danger">More than one request has this username. Check with them which is theirs; the time can help.</p>}
      </div>
      {!r.taken && (
        <label className="flex items-start gap-2.5 text-sm text-ink/75">
          <input type="checkbox" className="mt-0.5" checked={family} onChange={(e) => setFamily(e.target.checked)} />
          <span>Add to my family, so they use my Claude key and my Mac transcribes their recordings</span>
        </label>
      )}
      <div className="flex flex-wrap gap-2">
        {!r.taken && (
          <button className="btn-primary !py-1.5" disabled={busy} onClick={() => act(() => api.post(`/auth/requests/${r.id}/approve`, { family }))}>
            <Check size={15} /> Approve
          </button>
        )}
        <button className="btn-ghost !py-1.5" disabled={busy} onClick={() => act(() => api.delete(`/auth/requests/${r.id}`))}>
          <X size={15} /> Decline
        </button>
      </div>
    </li>
  );
}

function FamilyCard({ family, onChange }) {
  const [username, setUsername] = useState("");
  const [error, setError] = useState("");
  const { membership: mine, members } = family;
  const act = async (send) => {
    setError("");
    try {
      onChange((await send()).data);
      loadPeople();
      setUsername("");
    } catch (err) {
      setError(problem(err, "That didn't work. Try again."));
    }
  };
  const remove = (id, question) => window.confirm(question) && act(() => api.delete(`/family/members/${id}`));
  return (
    <div className="card space-y-4 p-6">
      <div>
        <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink"><HeartHandshake size={17} /> Family</h2>
        {family.can_invite && (
          <p className="text-sm text-ink/60">
            People here use your Claude key, which they never see, and your Mac transcribes their recordings. Everything
            else stays private to each of you, except the schedules you choose to share. You see the titles of recordings your Mac is working on.
          </p>
        )}
      </div>
      {mine && (
        <div className="space-y-3">
          <p className="text-sm text-ink/75">
            {mine.status === "joined"
              ? `You're in ${mine.owner_name}'s family. Your Claude requests are billed to ${mine.owner_name}, and ${mine.owner_name}'s Mac transcribes your recordings: it downloads the audio, sends back the transcript and deletes its copy. ${mine.owner_name} sees the titles in line and what your requests cost, but can't open your recordings here.`
              : `${mine.owner_name} invited you to their family. You'd use their Claude key, and their Mac would download and transcribe your recordings. They'd see the titles in line and what your requests cost, but couldn't open your recordings here.`}
          </p>
          <div className="flex flex-wrap gap-2">
            {mine.status === "invited" && <button className="btn-primary" onClick={() => act(() => api.post("/family/accept"))}>Join</button>}
            {mine.status === "invited"
              ? <button className="btn-ghost" onClick={() => act(() => api.delete(`/family/members/${mine.id}`))}>Decline</button>
              : <button className="btn-ghost" onClick={() => remove(mine.id, `Leave ${mine.owner_name}'s family? You'll need your own Claude key and Mac for new recordings.`)}>Leave family</button>}
          </div>
        </div>
      )}
      {members.length > 0 && (
        <ul className="divide-y divide-line rounded-xl border border-line">
          {members.map((m) => (
            <li key={m.id} className="flex items-center gap-3 px-4 py-3">
              <div className="min-w-0 flex-1">
                <p className="break-words font-semibold text-ink">{m.name}</p>
                <p className="break-words text-sm text-ink/60">
                  @{m.username} · {m.status === "invited" ? "invited, hasn't joined yet" : `${formatCost(m.spent_usd)} spent with your key`}
                </p>
              </div>
              <button className="btn-ghost !py-1.5" onClick={() => remove(m.id, m.status === "invited" ? `Cancel the invitation to ${m.name}?` : `Remove ${m.name}? They keep their account, but stop using your Claude key and Mac.`)}>
                {m.status === "invited" ? "Cancel" : "Remove"}
              </button>
            </li>
          ))}
        </ul>
      )}
      <SharingSwitches />
      {error && <p className="alert-error">{error}</p>}
      {family.can_invite && (
        <form className="flex flex-wrap items-end gap-2" onSubmit={(e) => { e.preventDefault(); act(() => api.post("/family/invite", { username })); }}>
          <label className="min-w-[12rem] flex-1"><span className="label">Invite someone who has an account</span>
            <input className="input" autoCapitalize="none" autoComplete="off" placeholder="Their username" value={username} onChange={(e) => setUsername(e.target.value)} />
          </label>
          <button className="btn-primary" disabled={!username.trim()}>Invite</button>
        </form>
      )}
    </div>
  );
}
