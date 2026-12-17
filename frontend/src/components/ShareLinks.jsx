import { useEffect, useState } from "react";
import { formatDistanceToNow, parseISO } from "date-fns";
import { Check, Copy, Link2, Loader2, Trash2 } from "lucide-react";
import api from "../lib/api";
import { shareUrl } from "../lib/studyGuides";

const EXPIRY = [
  { id: "", label: "Until I turn it off" },
  { id: "7", label: "For a week" },
  { id: "30", label: "For 30 days" },
];

const LOCAL_HOST = /^(localhost|127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)|\.local$/;

const when = (iso) => formatDistanceToNow(parseISO(iso.endsWith("Z") ? iso : `${iso}Z`), { addSuffix: true });

// Read-only links to a study guide that anyone can open without an account.
export default function ShareLinks({ guideId, onCount }) {
  const [links, setLinks] = useState(null);
  const [label, setLabel] = useState("");
  const [expiry, setExpiry] = useState("");
  const [busy, setBusy] = useState(false);
  const [copied, setCopied] = useState(null);
  const [error, setError] = useState(null);

  const load = () => api.get(`/study-guides/${guideId}/shares`).then((r) => { setLinks(r.data); onCount?.(r.data.length); }).catch(() => setLinks([]));
  useEffect(() => { load(); }, [guideId]); // eslint-disable-line react-hooks/exhaustive-deps

  const urlOf = (l) => l.url || shareUrl(l.path);

  const copy = async (l) => {
    try {
      await navigator.clipboard.writeText(urlOf(l));
      setCopied(l.id);
      setTimeout(() => setCopied(null), 2000);
    } catch {
      window.prompt("Copy this link", urlOf(l));
    }
  };

  const create = async (e) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const r = await api.post(`/study-guides/${guideId}/shares`, { label, expires_in_days: expiry ? Number(expiry) : null });
      setLabel("");
      await load();
      copy(r.data);
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't make a link.");
    } finally {
      setBusy(false);
    }
  };

  const revoke = async (l) => {
    if (!confirm(`Turn off this link${l.label ? ` for ${l.label}` : ""}? Anyone who has it won't be able to open the guide anymore.`)) return;
    await api.delete(`/shares/${l.id}`).catch(() => {});
    load();
  };

  const localOnly = links?.length > 0 && !links[0].url && LOCAL_HOST.test(window.location.hostname);

  return (
    <div className="space-y-4">
      <p className="text-sm text-ink/65">
        Anyone with a link can read this guide. They don't need an account, and they can't see anything else: not your lectures, recordings or other classes. Turn a link off any time.
      </p>
      <form onSubmit={create} className="flex flex-wrap items-center gap-2">
        <input className="input min-w-[10rem] flex-1" placeholder="Who it's for (optional)" value={label} onChange={(e) => setLabel(e.target.value)} maxLength={80} />
        <select className="input !w-auto" value={expiry} onChange={(e) => setExpiry(e.target.value)} aria-label="How long the link works">
          {EXPIRY.map((x) => <option key={x.id} value={x.id}>{x.label}</option>)}
        </select>
        <button className="btn-primary" type="submit" disabled={busy}>
          {busy ? <Loader2 size={16} className="animate-spin" /> : <Link2 size={16} />} Make link
        </button>
      </form>
      {error && <p className="alert-error">{error}</p>}
      {localOnly && (
        <p className="rounded-lg bg-accent/10 px-3 py-2 text-sm text-ink/75">
          These links use the address you're on now ({window.location.host}), which only works on your network. Open CourseLoad at your Cloudflare Tunnel address to copy links that work anywhere, or set PUBLIC_URL on the server.
        </p>
      )}
      {links?.length > 0 && (
        <ul className="divide-y divide-line/70 overflow-hidden rounded-xl border border-line">
          {links.map((l) => (
            <li key={l.id} className="flex flex-wrap items-center gap-3 px-4 py-3">
              <span className="min-w-0 flex-1">
                <span className="block truncate font-semibold text-ink">{l.label || "Link"}</span>
                <span className={`block text-xs ${l.expired ? "text-danger" : "text-ink/55"}`}>
                  Made {when(l.created_at)}
                  {" · "}
                  {l.views ? `opened ${l.views === 1 ? "once" : `${l.views} times`}, last ${when(l.last_viewed_at)}` : "not opened yet"}
                  {l.expires_at && (l.expired ? " · expired" : ` · works until ${new Date(`${l.expires_at}Z`).toLocaleDateString()}`)}
                </span>
              </span>
              <button className="btn-ghost !py-1.5 text-sm" onClick={() => copy(l)} disabled={l.expired}>
                {copied === l.id ? <Check size={14} /> : <Copy size={14} />} {copied === l.id ? "Copied" : "Copy link"}
              </button>
              <button className="icon-btn" onClick={() => revoke(l)} title="Turn off this link" aria-label={`Turn off ${l.label || "this link"}`}>
                <Trash2 size={15} />
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
