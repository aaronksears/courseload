import { useEffect, useState } from "react";
import { Smartphone, Download, Share, PlusSquare, MoreVertical, Check } from "lucide-react";
import api from "../lib/api";
import { useInstallPrompt } from "../lib/pwa";

const isIOS = () => /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);

const isAndroid = () => /android/i.test(navigator.userAgent);

function Step({ icon: Icon, children }) {
  return (
    <li className="flex items-start gap-3">
      <span className="mt-0.5 flex h-7 w-7 flex-shrink-0 items-center justify-center rounded-full bg-wash text-quiet">
        <Icon size={14} />
      </span>
      <span className="text-sm text-ink/75">{children}</span>
    </li>
  );
}

// Settings card: put CourseLoad on the home screen like an app.
export default function InstallCard() {
  const { installed, canPrompt, prompt } = useInstallPrompt();
  const [apk, setApk] = useState(null); // the newest Android build on this server
  useEffect(() => {
    if (isAndroid()) api.get("/android/latest").then((r) => r.data.build && setApk(r.data)).catch(() => {});
  }, []);

  if (apk) return <AndroidInstall apk={apk} />;

  return (
    <div className="card p-6">
      <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink">
        <Smartphone size={17} /> Install on your phone
      </h2>
      <p className="mb-4 text-sm text-quiet">
        CourseLoad can live on your home screen and open full screen like an app. It keeps the last assignments you
        loaded, so you can still read them with no signal.
      </p>

      {installed ? (
        <p className="alert-success inline-flex items-center gap-2">
          <Check size={15} /> You're using the installed app.
        </p>
      ) : canPrompt ? (
        <button onClick={prompt} className="btn-primary">
          <PlusSquare size={16} /> Install CourseLoad
        </button>
      ) : isIOS() ? (
        <ol className="space-y-2.5">
          <Step icon={Share}>Open this site in Safari and tap the Share button.</Step>
          <Step icon={PlusSquare}>Choose Add to Home Screen, then Add.</Step>
        </ol>
      ) : (
        <ol className="space-y-2.5">
          <Step icon={MoreVertical}>On Android, open this site in Chrome and tap the menu (three dots).</Step>
          <Step icon={PlusSquare}>Choose Install app or Add to Home screen.</Step>
          <Step icon={Smartphone}>On an iPhone, use Safari's Share button, then Add to Home Screen.</Step>
        </ol>
      )}
    </div>
  );
}

// On an Android phone, once the owner has published the app to this server.
function AndroidInstall({ apk }) {
  const setup = `courseload://setup?server=${encodeURIComponent(window.location.origin)}`;
  return (
    <div className="card p-6">
      <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink">
        <Smartphone size={17} /> CourseLoad for Android
      </h2>
      <p className="mb-4 text-sm text-quiet">
        Everything here, plus a recorder that keeps going with the screen off and works with no signal.
      </p>
      <div className="mb-5 flex flex-wrap gap-2">
        <a className="btn-primary" href={`/android/CourseLoad.apk?build=${apk.build}`}><Download size={16} /> Download the Android app</a>
        <a className="btn-ghost" href={setup}><Smartphone size={16} /> Open it</a>
      </div>
      <ol className="space-y-2.5">
        <Step icon={Download}>Open the downloaded file. If Android asks, allow installs from your browser.</Step>
        <Step icon={Check}>On a Samsung phone, if it says Auto Blocker stopped it, turn that off in Settings, then Security and privacy. You can turn it back on afterward.</Step>
        <Step icon={Smartphone}>Come back here and tap Open it, then sign in. The server address is filled in for you.</Step>
      </ol>
      <p className="mt-4 text-xs text-quiet">Build {apk.build}, {Math.max(1, Math.round(apk.size / 1048576))} MB</p>
    </div>
  );
}
