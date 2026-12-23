import { useEffect, useMemo, useRef, useState } from "react";
import { useNavigate, useParams, useSearchParams } from "react-router-dom";
import { ArrowLeft, Archive, ArchiveRestore, Pencil, Upload, Plus, MapPin, User, Clock, Hash, Globe, AudioLines } from "lucide-react";
import { useData } from "../context/DataContext";
import ClassFormModal from "../components/ClassFormModal";
import AssignmentFormModal from "../components/AssignmentFormModal";
import CalendarMonth from "../components/CalendarMonth";
import Modal from "../components/Modal";
import { formatTime } from "../lib/dates";
import { sortAssignments } from "../lib/sort";
import { siteHref } from "../lib/links";
import { TouchRow, Segmented } from "./ui";
import LectureSchedule from "../components/LectureSchedule";
import UploadRecording from "../components/UploadRecording";
import ClassNotes from "../components/ClassNotes";

const DAY_LABELS = { Su: "Sun", M: "Mon", Tu: "Tue", W: "Wed", Th: "Thu", F: "Fri", Sa: "Sat" };

// One class on a touch screen: its details, big buttons to add or import
// work, and its assignments as touch rows.
export default function TouchClass() {
  const { classId } = useParams();
  const navigate = useNavigate();
  const { allClasses: classes, allAssignments: assignments, setClassArchived, updateClass, deleteClass, createAssignment, updateAssignment, importXml } = useData();
  const fileInput = useRef(null);
  const [editOpen, setEditOpen] = useState(false);
  const [addOpen, setAddOpen] = useState(false);
  const [deleteOpen, setDeleteOpen] = useState(false);
  const [view, setView] = useState("open"); // open | done | calendar
  const [importMsg, setImportMsg] = useState(null);
  const [importing, setImporting] = useState(false);
  const [uploadOpen, setUploadOpen] = useState(false);
  const [reloadKey, setReloadKey] = useState(0);
  // Coming back from a note lands on the notes, not at the top.
  const [params] = useSearchParams();
  const notesRef = useRef(null);
  const toNotes = params.get("tab") === "notes" && classes.length > 0;
  useEffect(() => { if (toNotes) notesRef.current?.scrollIntoView(); }, [toNotes]);

  const klass = classes.find((c) => c.id === classId);
  const mine = useMemo(() => sortAssignments(assignments.filter((a) => a.class_id === classId), "due_date", "asc"), [assignments, classId]);
  const list = mine.filter((a) => (view === "done" ? a.status === "done" : a.status !== "done"));

  if (!klass) {
    return (
      <div className="px-4 py-16 text-center text-ink/55">
        Class not found. <button onClick={() => navigate("/")} className="text-accent underline">Back home</button>
      </div>
    );
  }

  const handleImport = async (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    setImporting(true);
    setImportMsg(null);
    try {
      const res = await importXml(classId, file);
      setImportMsg({ ok: true, text: `Imported ${res.created} assignment${res.created === 1 ? "" : "s"}.${res.duplicates_skipped ? " " + res.duplicates_skipped + " already existed." : ""}${res.errors.length ? " " + res.errors.length + " row(s) skipped: " + res.errors.join(" ") : ""}` });
    } catch (err) {
      setImportMsg({ ok: false, text: err?.response?.data?.detail || "Import failed. Check the file format." });
    } finally {
      setImporting(false);
      if (fileInput.current) fileInput.current.value = "";
    }
  };

  const days = klass.meeting_days ? klass.meeting_days.split(",").filter(Boolean) : [];
  const site = siteHref(klass.site_url);

  return (
    <div className="mx-auto max-w-3xl space-y-4 px-4 pt-3 md:px-6">
      <button onClick={() => navigate("/")} className="-ml-2 flex h-11 items-center gap-1.5 px-2 text-sm font-semibold text-ink/60">
        <ArrowLeft size={18} /> Home
      </button>

      <div className="card overflow-hidden">
        <div className="h-2" style={{ backgroundColor: klass.color }} />
        <div className="p-5">
          {(klass.class_number || klass.section) && (
            <p className="text-xs font-bold uppercase tracking-wide" style={{ color: klass.color }}>
              {klass.class_number} {klass.section && `· Sec ${klass.section}`}
            </p>
          )}
          <h1 className="font-display text-[2rem] leading-tight text-ink">{klass.name}</h1>
          <div className="mt-2 flex flex-wrap gap-x-4 gap-y-1.5 text-sm text-ink/60">
            {klass.professor && <span className="flex items-center gap-1.5"><User size={14} /> {klass.professor}</span>}
            {(klass.location || klass.room) && <span className="flex items-center gap-1.5"><MapPin size={14} /> {klass.location} {klass.room && `Rm ${klass.room}`}</span>}
            {(days.length > 0 || klass.start_time) && (
              <span className="flex items-center gap-1.5">
                <Clock size={14} /> {days.map((d) => DAY_LABELS[d] || d).join("/")}
                {klass.start_time && ` · ${formatTime(klass.start_time)}${klass.end_time ? " to " + formatTime(klass.end_time) : ""}`}
              </span>
            )}
            {klass.credits && <span className="flex items-center gap-1.5"><Hash size={14} /> {klass.credits} credits</span>}
            {klass.term && <span>{klass.term}</span>}
          </div>
          {klass.notes && <p className="mt-3 text-sm text-ink/60">{klass.notes}</p>}
          {klass.archived && <p className="mt-3 text-sm text-ink/50">Archived. This class is hidden from home and the planners.</p>}

          <div className={`mt-4 grid gap-2 ${site ? "grid-cols-3" : "grid-cols-2"}`}>
            {site && (
              <a href={site} target="_blank" rel="noopener noreferrer" className="btn-ghost h-12 !px-2">
                <Globe size={16} /> Site
              </a>
            )}
            <button onClick={() => setClassArchived(klass.id, !klass.archived)} className="btn-ghost h-12 !px-2">
              {klass.archived ? <ArchiveRestore size={16} /> : <Archive size={16} />} {klass.archived ? "Unarchive" : "Archive"}
            </button>
            <button onClick={() => setEditOpen(true)} className="btn-ghost h-12 !px-2">
              <Pencil size={16} /> Edit
            </button>
          </div>
        </div>
      </div>

      <div className="grid grid-cols-2 gap-2">
        <button onClick={() => setAddOpen(true)} className="btn-primary h-12">
          <Plus size={16} /> Assignment
        </button>
        <input ref={fileInput} type="file" accept=".csv,text/csv,.xml,text/xml" className="hidden" onChange={handleImport} />
        <button onClick={() => fileInput.current?.click()} disabled={importing} className="btn-ghost h-12">
          <Upload size={16} /> {importing ? "Importing..." : "Import file"}
        </button>
      </div>
      {importMsg && <p className={importMsg.ok ? "alert-success" : "alert-error"}>{importMsg.text}</p>}

      <section className="pt-2">
        <h2 className="mb-3 font-display text-2xl text-ink">
          Assignments <span className="text-sm font-normal text-ink/50">({mine.length})</span>
        </h2>
        <Segmented
          className="mb-4"
          value={view}
          onChange={setView}
          options={[
            ["open", "To do"],
            ["done", "Done"],
            ["calendar", "Calendar"],
          ]}
        />
        {view === "calendar" ? (
          <CalendarMonth assignments={mine} classesById={{ [classId]: klass }} />
        ) : list.length === 0 ? (
          <p className="card py-10 text-center text-sm text-ink/55">{view === "done" ? "Nothing finished yet." : "Nothing to do here."}</p>
        ) : (
          <div className="space-y-2">
            {list.map((a) => (
              <TouchRow key={a.id} assignment={a} klass={klass} onStatus={(id, s) => updateAssignment(id, { status: s })} />
            ))}
          </div>
        )}
      </section>

      <div ref={notesRef} className="scroll-mt-20 pt-2"><ClassNotes klass={klass} /></div>

      <section className="pt-2">
        <div className="mb-3 flex items-center justify-between gap-3">
          <h2 className="font-display text-2xl text-ink">Recordings</h2>
          <button onClick={() => setUploadOpen(true)} className="btn-ghost h-10 !px-4">
            <AudioLines size={16} /> Upload
          </button>
        </div>
        <div className="mb-4"><LectureSchedule klass={klass} reloadKey={reloadKey} onUploaded={() => setReloadKey((k) => k + 1)} /></div>
        <UploadRecording
          open={uploadOpen}
          onClose={() => setUploadOpen(false)}
          defaultClassId={klass.id}
          onDone={(id) => { setReloadKey((k) => k + 1); navigate(`/recordings/${id}`); }}
        />
      </section>

      <ClassFormModal
        open={editOpen}
        onClose={() => setEditOpen(false)}
        initial={klass}
        onSubmit={(payload) => updateClass(klass.id, payload)}
        onDelete={() => {
          setEditOpen(false);
          setDeleteOpen(true);
        }}
      />
      <AssignmentFormModal open={addOpen} onClose={() => setAddOpen(false)} classes={[klass]} defaultClassId={klass.id} lockClass onSubmit={createAssignment} />
      <Modal open={deleteOpen} onClose={() => setDeleteOpen(false)} title={`Delete ${klass.name}?`}>
        <p className="mb-4 text-sm text-ink/70">This deletes the class and all {mine.length} of its assignments. It can't be undone.</p>
        <div className="flex flex-col gap-2 pb-1">
          <button
            className="btn-danger h-12"
            onClick={async () => {
              setDeleteOpen(false);
              await deleteClass(klass.id);
              navigate("/");
            }}
          >
            Delete the class
          </button>
          <button className="btn-ghost h-12" onClick={() => setDeleteOpen(false)}>
            Cancel
          </button>
        </div>
      </Modal>
    </div>
  );
}
