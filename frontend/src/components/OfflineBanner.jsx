import { CloudOff } from "lucide-react";
import { useOffline } from "../lib/pwa";

// A slim note under the header while there's no connection.
export default function OfflineBanner() {
  const offline = useOffline();
  if (!offline) return null;
  return (
    <div className="border-b border-line/70 bg-wash/90 backdrop-blur-md">
      <p className="page flex items-center justify-center gap-2 py-2 text-center text-xs font-semibold text-ink/70">
        <CloudOff size={14} /> You're offline. Showing what you last saw; changes will need a connection.
      </p>
    </div>
  );
}
