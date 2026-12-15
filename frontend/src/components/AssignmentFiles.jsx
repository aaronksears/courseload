import { useCallback, useEffect, useRef, useState } from "react";
import { Paperclip, Upload, Trash2, FileText, Image as ImageIcon, File as FileIcon, Download } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";

const fmtSize = (n) => (n < 1024 ? `${n} B` : n < 1024 * 1024 ? `${(n / 1024).toFixed(0)} KB` : `${(n / 1024 / 1024).toFixed(1)} MB`);
const iconFor = (type) => (type.startsWith("image/") ? ImageIcon : type === "application/pdf" || type.startsWith("text/") ? FileText : FileIcon);

// Upload, list, open and delete files attached to one assignment.
// Drop files anywhere on the box, or click to pick them.
export default function AssignmentFiles({ assignmentId, compact = false }) {
  const { patchAssignmentLocal } = useData();
  const [files, setFiles] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [over, setOver] = useState(false);
  const input = useRef(null);

  const load = useCallback(async () => {
    const res = await api.get(`/assignments/${assignmentId}/files`);
    setFiles(res.data);
    patchAssignmentLocal?.(assignmentId, { file_count: res.data.length });
  }, [assignmentId]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    setFiles(null);
    load().catch(() => setFiles([]));
  }, [load]);

  const upload = async (list) => {
    if (!list?.length) return;
    setBusy(true);
    setError("");
    try {
      const form = new FormData();
      for (const f of list) form.append("files", f);
      await api.post(`/assignments/${assignmentId}/files`, form);
      await load();
    } catch (err) {
      setError(err?.response?.data?.detail || "Upload failed.");
    } finally {
      setBusy(false);
      if (input.current) input.current.value = "";
    }
  };

  const remove = async (f) => {
    if (!confirm(`Remove "${f.filename}"?`)) return;
    await api.delete(`/files/${f.id}`);
    await load();
  };

  return (
    <div>
      {files && files.length > 0 && (
        <ul className="mb-3 divide-y divide-line overflow-hidden rounded-xl border border-line">
          {files.map((f) => {
            const Icon = iconFor(f.content_type);
            return (
              <li key={f.id} className="flex items-center gap-3 bg-surface px-3 py-2.5">
                <span className="flex h-8 w-8 flex-shrink-0 items-center justify-center rounded-lg bg-wash text-ink/60">
                  <Icon size={16} />
                </span>
                <a href={`/api/files/${f.id}`} target="_blank" rel="noopener noreferrer" className="min-w-0 flex-1">
                  <span className="block truncate text-sm font-semibold text-ink hover:text-accent">{f.filename}</span>
                  <span className="block text-xs text-ink/55">{fmtSize(f.size)}</span>
                </a>
                <a href={`/api/files/${f.id}?download=true`} aria-label={`Download ${f.filename}`} title="Download" className="icon-btn !h-8 !w-8">
                  <Download size={15} />
                </a>
                <button type="button" onClick={() => remove(f)} aria-label={`Remove ${f.filename}`} title="Remove" className="icon-btn !h-8 !w-8 hover:!bg-danger/10 hover:!text-danger">
                  <Trash2 size={15} />
                </button>
              </li>
            );
          })}
        </ul>
      )}

      <button
        type="button"
        onClick={() => input.current?.click()}
        onDragOver={(e) => {
          e.preventDefault();
          setOver(true);
        }}
        onDragLeave={() => setOver(false)}
        onDrop={(e) => {
          e.preventDefault();
          setOver(false);
          upload(e.dataTransfer.files);
        }}
        disabled={busy}
        className={`flex w-full items-center justify-center gap-2 rounded-xl border border-dashed text-sm font-semibold transition ${
          compact ? "py-3" : "py-6"
        } ${over ? "border-accent bg-accent/10 text-accent" : "border-line text-ink/55 hover:border-ink/30 hover:text-ink"}`}
      >
        {busy ? <Upload size={15} className="animate-pulse" /> : <Paperclip size={15} />}
        {busy ? "Uploading..." : compact ? "Attach files" : "Drop files here or click to attach"}
      </button>
      <input ref={input} type="file" multiple className="hidden" onChange={(e) => upload(e.target.files)} />
      {error && <p className="alert-error mt-2">{error}</p>}
    </div>
  );
}
