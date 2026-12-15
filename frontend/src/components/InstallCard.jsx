import { Smartphone, Share, PlusSquare, MoreVertical, Check } from "lucide-react";
import { useInstallPrompt } from "../lib/pwa";

const isIOS = () => /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);

function Step({ icon: Icon, children }) {
  return (
    <li className="flex items-start gap-3">
      <span className="mt-0.5 flex h-7 w-7 flex-shrink-0 items-center justify-center rounded-full bg-wash text-ink/70">
        <Icon size={14} />
      </span>
      <span className="text-sm text-ink/75">{children}</span>
    </li>
  );
}

// Settings card: put CourseLoad on the home screen like an app.
export default function InstallCard() {
  const { installed, canPrompt, prompt } = useInstallPrompt();

  return (
    <div className="card p-6">
      <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink">
        <Smartphone size={17} /> Install on your phone
      </h2>
      <p className="mb-4 text-sm text-ink/60">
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
