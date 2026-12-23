import { useEffect, useState } from "react";
import { Sunrise, Smartphone, Laptop, Trash2, Send, Loader2, BellRing } from "lucide-react";
import api from "../lib/api";
import { macRequest, useMacState } from "../lib/macApp";
import { currentEndpoint, enablePush, pushSupport, removeDevice } from "../lib/push";
import { androidRequest, useAndroidState } from "../lib/androidApp";

const errText = (e) => e?.response?.data?.detail || e?.message || String(e);

// Settings > Account and app: the morning digest notification, the time it
// comes, and which devices get it.
export default function DigestCard() {
  const [s, setS] = useState(null);
  const [preview, setPreview] = useState(null);
  const [mine, setMine] = useState(null);
  const [busy, setBusy] = useState(null);
  const [msg, setMsg] = useState(null);
  const mac = useMacState();
  const android = useAndroidState();
  const support = pushSupport();

  useEffect(() => {
    api.get("/digest/settings").then((r) => setS(r.data)).catch(() => setS(false));
    api.get("/digest").then((r) => setPreview(r.data)).catch(() => {});
    currentEndpoint().then(setMine);
  }, []);

  if (s === false) return null;

  const save = async (patch) => {
    const r = await api.put("/digest/settings", patch);
    setS(r.data);
    if (mac.available) macRequest("digest.refresh").catch(() => {});
    if (android.available) androidRequest("digest.refresh").catch(() => {});
  };

  const run = async (key, fn) => {
    setBusy(key);
    setMsg(null);
    try {
      await fn();
    } catch (e) {
      setMsg({ ok: false, text: errText(e) });
    } finally {
      setBusy(null);
    }
  };

  const turnOnHere = () => run("enable", async () => {
    setS(await enablePush());
    setMine(await currentEndpoint());
    setMsg({ ok: true, text: "This device will get the digest. Send a test to see it." });
  });

  const test = () => run("test", async () => {
    let shown = 0;
    if (mac.available && mac.state?.digest?.enabled) {
      await macRequest("digest.test");
      shown += 1;
    }
    if (android.available && android.state?.digest) {
      await androidRequest("digest.test");
      shown += 1;
    }
    const { data } = await api.post("/digest/test");
    shown += data.sent;
    setPreview(data.digest);
    if (data.removed) setS((await api.get("/digest/settings")).data);
    setMsg(shown
      ? { ok: true, text: `Sent to ${shown} device${shown === 1 ? "" : "s"}.` }
      : { ok: false, text: "No devices get the digest yet. Turn it on for this device first." });
  });

  const thisDeviceOn = !!mine && s?.devices?.some((d) => d.endpoint === mine);
  const devices = s?.devices || [];

  return (
    <div id="digest" className="card scroll-mt-24 space-y-5 p-6">
      <div>
        <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink">
          <Sunrise size={17} /> Morning digest
        </h2>
        <p className="text-sm text-ink/60">
          One notification each morning with what you planned for today, what's due soon, your classes and the next test.
        </p>
      </div>

      {s === null ? (
        <p className="text-sm text-ink/50">Loading…</p>
      ) : (
        <>
          <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
            <label className="flex items-center gap-2 text-sm font-semibold text-ink">
              <input type="checkbox" checked={s.enabled} onChange={(e) => save({ enabled: e.target.checked })} />
              Send me a morning digest
            </label>
            {s.enabled && (
              <label className="flex items-center gap-2 text-sm text-ink/70">
                at
                <input
                  type="time"
                  className="input !w-auto !py-1"
                  value={s.time}
                  onChange={(e) => e.target.value && save({ time: e.target.value })}
                />
              </label>
            )}
          </div>

          {preview && (
            <div>
              <p className="label">Today it would say</p>
              <div className="flex gap-3 rounded-2xl border border-line bg-wash/60 p-3.5">
                <img src="/icon-192.png" alt="" className="h-10 w-10 flex-shrink-0 rounded-[0.6rem]" />
                <div className="min-w-0">
                  <p className="text-sm font-semibold text-ink">{preview.title}</p>
                  <p className="whitespace-pre-line text-sm leading-snug text-ink/70">{preview.body}</p>
                </div>
              </div>
            </div>
          )}

          <div className="space-y-2">
            <p className="label">Where it shows up</p>
            <div className="divide-y divide-line rounded-xl border border-line">
              {mac.available && (
                <label className="flex items-center gap-3 px-4 py-3 text-sm">
                  <Laptop size={16} className="text-ink/55" />
                  <span className="flex-1 font-semibold text-ink">This Mac</span>
                  <input
                    type="checkbox"
                    checked={!!mac.state?.digest?.enabled}
                    onChange={(e) => macRequest("settings.set", { digest: e.target.checked }).then(mac.refresh)}
                  />
                </label>
              )}
              {android.available && (
                <label className="flex items-center gap-3 px-4 py-3 text-sm">
                  <Smartphone size={16} className="text-ink/55" />
                  <span className="flex-1 font-semibold text-ink">This phone</span>
                  <input
                    type="checkbox"
                    checked={!!android.state?.digest}
                    onChange={(e) => {
                      const digest = e.target.checked;
                      run("android", () => android.set({ digest }));
                    }}
                  />
                </label>
              )}
              {devices.map((d) => (
                <div key={d.id} className="flex items-center gap-3 px-4 py-3 text-sm">
                  <Smartphone size={16} className="text-ink/55" />
                  <span className="min-w-0 flex-1">
                    <span className="font-semibold text-ink">{d.label}</span>
                    {d.endpoint === mine && <span className="ml-2 text-xs text-ink/50">this device</span>}
                  </span>
                  <button
                    className="btn-ghost !px-2 !py-1"
                    title="Stop sending to this device"
                    onClick={() => run(`rm-${d.id}`, async () => setS(await removeDevice(d)))}
                  >
                    <Trash2 size={15} />
                  </button>
                </div>
              ))}
              {!mac.available && !android.available && devices.length === 0 && (
                <p className="px-4 py-3 text-sm text-ink/50">No devices yet.</p>
              )}
            </div>

            {support === "ready" && !thisDeviceOn && (
              <button className="btn-primary" onClick={turnOnHere} disabled={busy === "enable"}>
                {busy === "enable" ? <Loader2 size={15} className="animate-spin" /> : <BellRing size={15} />}
                Get it on this device
              </button>
            )}
            {support === "install-first" && (
              <p className="text-sm text-ink/65">
                To get it on this iPhone, add CourseLoad to your Home Screen (Share, then Add to Home Screen), open it
                from there and come back to this page.
              </p>
            )}
            {support === "mac-app" && (
              <p className="text-xs text-ink/55">
                For your iPhone, open CourseLoad from its Home Screen icon, go to Settings and tap Get it on this device.
              </p>
            )}
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <button className="btn-ghost" onClick={test} disabled={busy === "test"}>
              {busy === "test" ? <Loader2 size={15} className="animate-spin" /> : <Send size={15} />}
              Send a test now
            </button>
            <span className="text-xs text-ink/50">Times are in {s.timezone.replace("_", " ")}.</span>
          </div>
        </>
      )}
      {msg && <p className={msg.ok ? "alert-success" : "alert-error"}>{msg.text}</p>}
    </div>
  );
}
