import { CloudOff } from "lucide-react";
import { useData } from "../context/DataContext";

// Stands in for the classes until they've loaded, so a slow or failed load never looks like an empty account.
export default function LoadState() {
  const { loadError, loading, loadAll } = useData();
  if (loadError && !loading) {
    return (
      <div role="alert" className="card flex flex-col items-center gap-3 px-6 py-14 text-center">
        <CloudOff className="text-accent" size={36} strokeWidth={1.6} />
        <p className="font-display text-2xl text-ink">Couldn't load your classes</p>
        <p className="max-w-sm text-sm text-ink/70">Your work is still saved. Check your connection, then try again.</p>
        <button type="button" onClick={() => loadAll().catch(() => {})} className="btn-primary mt-2">Try again</button>
      </div>
    );
  }
  return (
    <div role="status" aria-label="Loading your classes" className="space-y-8">
      <div className="card h-36 animate-pulse" />
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-4">
        {[0, 1, 2, 3].map((i) => <div key={i} className="card h-[4.5rem] animate-pulse" />)}
      </div>
    </div>
  );
}
