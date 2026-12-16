import { useMemo, useRef, useState } from "react";
import { useNavigate, useParams, useSearchParams } from "react-router-dom";
import { ArrowLeft, Archive, ArchiveRestore, Pencil, Upload, Download, Plus, List, CalendarRange, MapPin, User, Clock, Hash, Globe, ClipboardList, AudioLines, Mic } from "lucide-react";
import { useData } from "../context/DataContext";
import ClassFormModal from "../components/ClassFormModal";
import AssignmentFormModal from "../components/AssignmentFormModal";
import AssignmentRow from "../components/AssignmentRow";
import CalendarMonth from "../components/CalendarMonth";
import SortBar from "../components/SortBar";
import { formatTime } from "../lib/dates";
import { sortAssignments } from "../lib/sort";
import { siteHref } from "../lib/links";
import Tabs from "../components/Tabs";
import RecordingList from "../components/RecordingList";
import UploadRecording from "../components/UploadRecording";
import LectureSchedule from "../components/LectureSchedule";
import { inMacApp } from "../lib/macApp";

const DAY_LABELS = { Su: "Sun", M: "Mon", Tu: "Tue", W: "Wed", Th: "Thu", F: "Fri", Sa: "Sat" };

export default function ClassDetail() {
  const { classId } = useParams();
  const navigate = useNavigate();
  const { allClasses: classes, allAssignments: assignments, setClassArchived, updateClass, deleteClass, createAssignment, updateAssignment, importXml } = useData();
  const fileInput = useRef(null);

  const [editOpen, setEditOpen] = useState(false);
  const [addOpen, setAddOpen] = useState(false);
  const [view, setView] = useState("list");
  const [importMsg, setImportMsg] = useState(null);
  const [importing, setImporting] = useState(false);
  const [sortKey, setSortKey] = useState("due_date");
  const [sortDir, setSortDir] = useState("asc");
  const [params, setParams] = useSearchParams();
  const tab = params.get("tab") === "recordings" ? "recordings" : "assignments";
  const setTab = (t) => setParams(t === "assignments" ? {} : { tab: t }, { replace: true });
  const [uploadOpen, setUploadOpen] = useState(false);
  const [reloadKey, setReloadKey] = useState(0);

  const klass = classes.find((c) => c.id === classId);
  const classAssignments = useMemo(
    () => sortAssignments(assignments.filter((a) => a.class_id === classId), sortKey, sortDir),
    [assignments, classId, sortKey, sortDir]
  );
  const classesById = useMemo(() => ({ [classId]: klass }), [classId, klass]);

  if (!klass) {
    return (
      <div className="mx-auto max-w-3xl px-4 py-16 text-center text-ink/50">
        Class not found. <button onClick={() => navigate("/")} className="text-accent underline">Back to dashboard</button>
      </div>
    );
  }

  const handleStatus = (id, status) => updateAssignment(id, { status });

  const handleDeleteClass = async (id) => {
    if (!confirm(`Delete "${klass.name}" and all of its assignments? This can't be undone.`)) return;
    await deleteClass(id);
    navigate("/");
  };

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

  return (
    <div className="page space-y-6 py-8">
      <button onClick={() => navigate("/")} className="flex items-center gap-1.5 text-sm font-semibold text-ink/50 hover:text-ink">
        <ArrowLeft size={16} /> All classes
      </button>

      <div className="card overflow-hidden">
        <div className="h-2" style={{ backgroundColor: klass.color }} />
        <div className="flex flex-wrap items-start justify-between gap-4 p-6">
          <div>
            <div className="flex items-center gap-2 text-xs font-bold uppercase tracking-wide" style={{ color: klass.color }}>
              {klass.class_number} {klass.section && `· Sec ${klass.section}`}
            </div>
            <h1 className="font-display text-4xl leading-tight text-ink">{klass.name}</h1>
            <div className="mt-3 flex flex-wrap gap-x-5 gap-y-1.5 text-sm text-ink/55">
              {klass.professor && (
                <span className="flex items-center gap-1.5"><User size={14} /> {klass.professor}</span>
              )}
              {(klass.location || klass.room) && (
                <span className="flex items-center gap-1.5"><MapPin size={14} /> {klass.location} {klass.room && `Rm ${klass.room}`}</span>
              )}
              {(days.length > 0 || klass.start_time) && (
                <span className="flex items-center gap-1.5">
                  <Clock size={14} /> {days.map((d) => DAY_LABELS[d] || d).join("/")}
                  {klass.start_time && ` · ${formatTime(klass.start_time)}${klass.end_time ? "–" + formatTime(klass.end_time) : ""}`}
                </span>
              )}
              {klass.credits && (
                <span className="flex items-center gap-1.5"><Hash size={14} /> {klass.credits} credits</span>
              )}
              {klass.term && <span>{klass.term}</span>}
              {siteHref(klass.site_url) && (
                <a href={siteHref(klass.site_url)} target="_blank" rel="noopener noreferrer" className="flex items-center gap-1.5 font-semibold text-accent hover:underline">
                  <Globe size={14} /> Course site
                </a>
              )}
            </div>
            {klass.notes && <p className="mt-3 max-w-2xl text-sm text-ink/60">{klass.notes}</p>}
            {klass.archived && (
              <p className="mt-3 text-sm text-ink/50">Archived. This class is hidden from the dashboard and planner.</p>
            )}
          </div>
          <div className="flex shrink-0 items-center gap-2">
            <button
              onClick={() => setClassArchived(klass.id, !klass.archived)}
              className="btn-ghost"
              title={klass.archived ? "Show this class on the dashboard and planner again" : "Hide this class once the semester is over"}
            >
              {klass.archived ? <ArchiveRestore size={15} /> : <Archive size={15} />} {klass.archived ? "Unarchive" : "Archive"}
            </button>
            <button onClick={() => setEditOpen(true)} className="btn-ghost">
              <Pencil size={15} /> Edit
            </button>
          </div>
        </div>
      </div>

      <Tabs
        tabs={[
          { id: "assignments", label: "Assignments", icon: ClipboardList, count: classAssignments.length },
          { id: "recordings", label: "Recordings", icon: AudioLines },
        ]}
        value={tab}
        onChange={setTab}
      />

      {tab === "assignments" && (
        <>
        {/* Upload / input section */}
        <div className="card flex flex-wrap items-center justify-between gap-4 p-5">
          <h2 className="font-display text-xl text-ink">Add assignments</h2>
          <div className="flex flex-wrap items-center gap-2">
            <a href="/api/import/csv-template" className="inline-flex items-center gap-1.5 rounded-full px-3 py-2.5 text-sm font-semibold text-accent transition hover:bg-wash">
              <Download size={16} /> CSV template
            </a>
            <input ref={fileInput} type="file" accept=".csv,text/csv,.xml,text/xml" className="hidden" onChange={handleImport} />
            <button onClick={() => fileInput.current?.click()} disabled={importing} className="btn-ghost">
              <Upload size={16} /> {importing ? "Importing…" : "Import file"}
            </button>
            <button onClick={() => setAddOpen(true)} className="btn-primary">
              <Plus size={16} /> Add assignment
            </button>
          </div>
        </div>
        {importMsg && (
          <p className={`-mt-3 ${importMsg.ok ? "alert-success" : "alert-error"}`}>
            {importMsg.text}
          </p>
        )}

        {/* Assignments */}
        <section>
          <div className="mb-4 flex items-center justify-between">
            <h2 className="font-display text-2xl text-ink">
              Assignments <span className="text-sm font-normal text-ink/50">({classAssignments.length})</span>
            </h2>
            <div className="flex flex-wrap items-center gap-2">
              {view === "list" && (
                <SortBar sortKey={sortKey} setSortKey={setSortKey} sortDir={sortDir} setSortDir={setSortDir} />
              )}
              <div className="segmented">
                <button aria-pressed={view === "list"} onClick={() => setView("list")}>
                  <List size={14} /> List
                </button>
                <button aria-pressed={view === "calendar"} onClick={() => setView("calendar")}>
                  <CalendarRange size={14} /> Calendar
                </button>
              </div>
            </div>
          </div>

          {view === "list" ? (
            classAssignments.length === 0 ? (
              <p className="py-8 text-center text-sm text-ink/55">No assignments yet. Import a spreadsheet or add one above.</p>
            ) : (
              <div className="space-y-2">
                {classAssignments.map((a) => (
                  <AssignmentRow key={a.id} assignment={a} klass={klass} onStatusChange={handleStatus} showClass={false} />
                ))}
              </div>
            )
          ) : (
            <CalendarMonth assignments={classAssignments} classesById={classesById} />
          )}
        </section>
        </>
      )}

      {tab === "recordings" && (
        <section className="space-y-4">
          <div className="card flex flex-wrap items-center justify-between gap-4 p-5">
            <div>
              <h2 className="font-display text-xl text-ink">Lecture recordings</h2>
              <p className="text-sm text-ink/55">Record in the CourseLoad Mac app, or upload a Voice Memo.</p>
            </div>
            <div className="flex flex-wrap gap-2">
              {inMacApp() && (
                <button onClick={() => navigate(`/record?class=${klass.id}`)} className="btn-primary">
                  <Mic size={16} /> Record
                </button>
              )}
              <button onClick={() => setUploadOpen(true)} className={inMacApp() ? "btn-ghost" : "btn-primary"}>
                <Upload size={16} /> Upload recording
              </button>
            </div>
          </div>
          <LectureSchedule klass={klass} reloadKey={reloadKey} onUploaded={(id) => { setReloadKey((k) => k + 1); navigate(`/recordings/${id}`); }} />
          <h3 className="pt-2 font-display text-lg text-ink">All recordings</h3>
          <RecordingList classId={klass.id} showClass={false} reloadKey={reloadKey} emptyText="No recordings for this class yet." />
          <UploadRecording
            open={uploadOpen}
            onClose={() => setUploadOpen(false)}
            defaultClassId={klass.id}
            onDone={(id) => { setReloadKey((k) => k + 1); navigate(`/recordings/${id}`); }}
          />
        </section>
      )}

      <ClassFormModal open={editOpen} onClose={() => setEditOpen(false)} initial={klass} onSubmit={(payload) => updateClass(klass.id, payload)} onDelete={handleDeleteClass} />
      <AssignmentFormModal
        open={addOpen}
        onClose={() => setAddOpen(false)}
        classes={[klass]}
        defaultClassId={klass.id}
        lockClass
        onSubmit={createAssignment}
      />
    </div>
  );
}
