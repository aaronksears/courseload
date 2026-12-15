import { useRef, useState } from "react";
import { FileSpreadsheet, Upload, Download } from "lucide-react";
import { useData } from "../context/DataContext";

// Import assignments for every class at once from a CSV spreadsheet.
// Each row names its class in a "class" column; classes that don't exist yet are created.
export default function SpreadsheetImport() {
  const { importFile } = useData();
  const fileInput = useRef(null);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState(null);

  const handleFile = async (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    setBusy(true);
    setMsg(null);
    try {
      const res = await importFile(null, file);
      const parts = [`Imported ${res.created} assignment${res.created === 1 ? "" : "s"}.`];
      if (res.classes_created?.length) parts.push(`New classes: ${res.classes_created.join(", ")}.`);
      if (res.duplicates_skipped) parts.push(`${res.duplicates_skipped} already existed.`);
      if (res.errors?.length) parts.push(`${res.errors.length} row(s) skipped: ${res.errors.join(" ")}`);
      setMsg({ ok: true, text: parts.join(" ") });
    } catch (err) {
      setMsg({ ok: false, text: err?.response?.data?.detail || "Import failed. Check the file format." });
    } finally {
      setBusy(false);
      if (fileInput.current) fileInput.current.value = "";
    }
  };

  return (
    <div className="card p-6">
      <h2 className="mb-2 flex items-center gap-2 font-display text-base font-bold text-ink">
        <FileSpreadsheet size={17} /> Import from a spreadsheet
      </h2>
      <p className="mb-4 text-sm text-ink/55">
        Fill in the template in Excel, Google Sheets or Numbers, save it as CSV, and upload it here.
        Use the class column to say which class each assignment belongs to. Re-uploading the same
        sheet only adds the new rows.
      </p>
      <div className="flex flex-wrap items-center gap-2">
        <a href="/api/import/csv-template" className="btn-ghost">
          <Download size={16} /> Template
        </a>
        <input ref={fileInput} type="file" accept=".csv,text/csv" className="hidden" onChange={handleFile} />
        <button onClick={() => fileInput.current?.click()} disabled={busy} className="btn-primary">
          <Upload size={16} /> {busy ? "Importing…" : "Upload CSV"}
        </button>
      </div>
      {msg && (
        <p className={`mt-4 rounded-xl px-3 py-2 text-sm ${msg.ok ? "bg-emerald-50 text-emerald-700" : "bg-red-50 text-red-600"}`}>{msg.text}</p>
      )}
    </div>
  );
}
