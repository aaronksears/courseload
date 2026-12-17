import { useEffect, useState } from "react";
import { Server, HardDrive, DatabaseBackup, Cloud, Download, Loader2, RefreshCw, CheckCircle2, AlertTriangle, XCircle, HelpCircle } from "lucide-react";
import api from "../lib/api";
import { formatBytes } from "../lib/recordings";

// Categorical slots in fixed order (validated palette), gray for "other".
const PART_COLORS = { recordings: "#257de0", uploads: "#f47230", database: "#00b894", backups: "#f2a600", other: "#a3a3a3" };

const ago = (iso) => {
  const mins = Math.round((Date.now() - new Date(iso).getTime()) / 60000);
  if (mins < 2) return "just now";
  if (mins < 60) return `${mins} minutes ago`;
  const hours = Math.round(mins / 60);
  if (hours < 36) return `${hours} hour${hours === 1 ? "" : "s"} ago`;
  const days = Math.round(hours / 24);
  return `${days} days ago`;
};

const uptime = (sec) => {
  const d = Math.floor(sec / 86400);
  const h = Math.floor((sec % 86400) / 3600);
  return d ? `${d} day${d === 1 ? "" : "s"}, ${h} hr` : h ? `${h} hr` : `${Math.max(1, Math.floor(sec / 60))} min`;
};

function Status({ kind, children }) {
  const map = {
    good: [CheckCircle2, "text-success"],
    warn: [AlertTriangle, "text-[#c98a00]"],
    bad: [XCircle, "text-danger"],
    unknown: [HelpCircle, "text-ink/45"],
  };
  const [Icon, cls] = map[kind];
  return (
    <span className={`inline-flex items-center gap-1.5 text-sm font-semibold ${cls}`}>
      <Icon size={15} /> <span className="text-ink">{children}</span>
    </span>
  );
}

function Section({ icon: Icon, title, status, children }) {
  return (
    <div className="space-y-3 border-t border-line/70 pt-4 first:border-0 first:pt-0">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <p className="flex items-center gap-2 font-semibold text-ink"><Icon size={16} className="text-ink/60" /> {title}</p>
        {status}
      </div>
      {children}
    </div>
  );
}

function DiskMeter({ disk }) {
  const [hover, setHover] = useState(null);
  const parts = disk.parts.filter((p) => p.bytes > 0);
  return (
    <div className="space-y-3">
      <div className="relative flex h-4 w-full gap-[2px] overflow-hidden rounded-full bg-wash" role="img"
        aria-label={`${formatBytes(disk.used)} used of ${formatBytes(disk.total)}`}>
        {parts.map((p) => (
          <div
            key={p.id}
            className="h-full transition-opacity first:rounded-l-full"
            style={{ width: `${(p.bytes / disk.total) * 100}%`, minWidth: 3, background: PART_COLORS[p.id], opacity: hover && hover !== p.id ? 0.45 : 1 }}
            onMouseEnter={() => setHover(p.id)}
            onMouseLeave={() => setHover(null)}
            title={`${p.label}: ${formatBytes(p.bytes)}`}
          />
        ))}
      </div>
      <div className="grid gap-x-6 gap-y-1.5 text-sm sm:grid-cols-2">
        {disk.parts.map((p) => (
          <div key={p.id} className={`flex items-center gap-2 ${hover && hover !== p.id ? "opacity-50" : ""}`}
            onMouseEnter={() => setHover(p.id)} onMouseLeave={() => setHover(null)}>
            <span className="h-2.5 w-2.5 flex-shrink-0 rounded-full" style={{ background: PART_COLORS[p.id] }} />
            <span className="flex-1 text-ink/70">{p.label}</span>
            <span className="tabular-nums text-ink">{formatBytes(p.bytes)}</span>
          </div>
        ))}
        <div className="flex items-center gap-2">
          <span className="h-2.5 w-2.5 flex-shrink-0 rounded-full border border-line bg-wash" />
          <span className="flex-1 text-ink/70">Free</span>
          <span className="tabular-nums text-ink">{formatBytes(disk.free)}</span>
        </div>
      </div>
      {disk.low && (
        <div className="alert-error space-y-1 text-sm">
          <p>The disk is {disk.percent}% full. Recordings stop uploading when it runs out.</p>
          <p className="text-ink/70">
            To grow it, in Proxmox select the CourseLoad container, open <b>Resources</b>, select <b>Root Disk</b> and
            choose <b>Volume Action &gt; Resize</b>. It takes effect right away. Or download and delete last term's audio
            and photos.
          </p>
        </div>
      )}
    </div>
  );
}

// Settings > Server, for the app's owner: disk space, backups and the tunnel.
export default function ServerHealthCard() {
  const [h, setH] = useState(null);
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(null);

  const load = () => {
    setBusy((b) => b || "load");
    return api.get("/server/health")
      .then((r) => { setH(r.data); setError(null); })
      .catch((e) => setError(e?.response?.status === 403 ? "owner" : "Couldn't reach the server."))
      .finally(() => setBusy(null));
  };
  useEffect(() => { load(); }, []);

  const backupNow = async () => {
    setBusy("backup");
    try {
      await api.post("/server/backups");
      await load();
    } catch (e) {
      setError(e?.response?.data?.detail || "The backup didn't work.");
      setBusy(null);
    }
  };

  if (error === "owner") {
    return (
      <div className="card p-6 text-sm text-ink/60">Only the app's owner can see the server's health.</div>
    );
  }

  const disk = h?.disk;
  const b = h?.backups;
  const t = h?.tunnel;
  const diskStatus = !disk ? null : disk.low
    ? <Status kind="warn">{formatBytes(disk.free)} free</Status>
    : <Status kind="good">{formatBytes(disk.free)} free of {formatBytes(disk.total)}</Status>;
  const backupStatus = !b ? null : !b.last
    ? <Status kind="bad">No backups yet</Status>
    : <Status kind={b.ok ? "good" : "warn"}>Last one {ago(b.last.at)}</Status>;
  const tunnelStatus = !t ? null : t.state === "connected"
    ? <Status kind="good">Connected</Status>
    : t.state === "down" ? <Status kind="bad">Down</Status>
      : <Status kind="unknown">Can't tell</Status>;

  return (
    <div id="server" className="card scroll-mt-24 space-y-5 p-6">
      <div className="flex items-start justify-between gap-3">
        <div>
          <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink">
            <Server size={17} /> Server health
          </h2>
          <p className="text-sm text-ink/60">How the homelab server running CourseLoad is doing.</p>
        </div>
        <button className="btn-ghost !px-2.5 !py-1.5" onClick={load} disabled={!!busy} title="Check again">
          <RefreshCw size={15} className={busy === "load" ? "animate-spin" : ""} />
        </button>
      </div>

      {!h && !error && <p className="text-sm text-ink/50">Checking…</p>}
      {error && <p className="alert-error">{error}</p>}

      {h && (
        <div className="space-y-5">
          <Section icon={HardDrive} title="Disk space" status={diskStatus}>
            <DiskMeter disk={disk} />
          </Section>

          <Section icon={DatabaseBackup} title="Backups" status={backupStatus}>
            <p className="text-sm text-ink/60">
              {b.nightly_hour >= 0
                ? `The database is copied every night after ${b.nightly_hour}:00 and the last ${b.keep_nightly} are kept, plus one before each update. `
                : "Nightly backups are off. "}
              These hold your classes, assignments, notes, transcripts and summaries. Audio and attached files are covered by a
              Proxmox backup of the whole container.
            </p>
            {b.recent.length > 0 && (
              <div className="divide-y divide-line rounded-xl border border-line text-sm">
                {b.recent.slice(0, 4).map((r) => (
                  <div key={r.name} className="flex items-center gap-3 px-4 py-2">
                    <span className="flex-1 text-ink">{r.kind}</span>
                    <span className="text-ink/55">{ago(r.at)}</span>
                    <span className="w-16 text-right tabular-nums text-ink/55">{formatBytes(r.size)}</span>
                    <a className="btn-ghost !px-2 !py-1" href={`/api/server/backups/${encodeURIComponent(r.name)}`} title="Download">
                      <Download size={14} />
                    </a>
                  </div>
                ))}
              </div>
            )}
            <button className="btn-ghost" onClick={backupNow} disabled={!!busy}>
              {busy === "backup" ? <Loader2 size={15} className="animate-spin" /> : <DatabaseBackup size={15} />}
              Back up now
            </button>
          </Section>

          <Section icon={Cloud} title="Cloudflare tunnel" status={tunnelStatus}>
            <p className="text-sm text-ink/60">
              {t.state === "connected" && `Your web address works: ${t.connections} live link${t.connections === 1 ? "" : "s"} to Cloudflare.`}
              {t.state === "down" && "cloudflared is running but can't reach Cloudflare, so your web address won't load from outside your home network. Check the tunnel in the Cloudflare dashboard."}
              {t.state === "unknown" && (
                <>
                  The app can't ask the tunnel how it's doing.{" "}
                  {t.via_cloudflare ? "This page did come through Cloudflare, so the tunnel is working right now. " : ""}
                  To turn on this check, run <code className="rounded bg-wash px-1 text-xs">docker compose up -d cloudflared</code> once
                  in the CourseLoad folder on the server.
                </>
              )}
              {t.state === "off" && "The tunnel check is turned off."}
            </p>
          </Section>

          <p className="border-t border-line/70 pt-4 text-xs text-ink/50">
            CourseLoad {h.app.version ? <span className="font-mono">{h.app.version.slice(0, 7)}</span> : "(local build)"} · running for {uptime(h.app.uptime_sec)}
          </p>
        </div>
      )}
    </div>
  );
}
