import { Routes, Route } from "react-router-dom";
import OfflineBanner from "../components/OfflineBanner";
import ShortcutGuide from "../components/ShortcutGuide";
import GlobalCreate from "../components/GlobalCreate";
import Celebrations from "../components/Celebrations";
import QuickAdd from "../components/QuickAdd";
import Toasts from "../components/Toasts";
import { ShortcutsProvider } from "../lib/shortcuts";
import ProtectedRoute from "../components/ProtectedRoute";
import Login from "../pages/Login";
import Register from "../pages/Register";
import TouchClass from "./TouchClass";
import SemesterSetup from "../pages/SemesterSetup";
import TouchShell from "./TouchShell";
import { TouchQuickViewProvider } from "./TouchQuickView";
import TouchDashboard from "./TouchDashboard";
import TouchWeek from "./TouchWeek";
import TouchDay from "./TouchDay";
import TouchAssignment from "./TouchAssignment";
import TouchSettings from "./TouchSettings";
import Recordings from "../pages/Recordings";
import RecordingDetail from "../pages/RecordingDetail";
import Record from "../pages/Record";
import Lecture from "../pages/Lecture";
import StudyGuide from "../pages/StudyGuide";
import Notes from "../pages/Notes";
import Note from "../pages/Note";
import Handwriting from "../pages/Handwriting";
import NoteDrafts from "../components/NoteDrafts";

// The phone and tablet app. Same data, API and routes as the desktop app in
// src/App.jsx, but its own screens, so changes here never touch the desktop.
// The semester wizard and the forms are shared; index.css makes their
// controls touch-sized.
function Shell({ children }) {
  return (
    <ProtectedRoute>
      <ShortcutsProvider>
        <TouchQuickViewProvider>
          <TouchShell>
            <OfflineBanner />
            {children}
          </TouchShell>
          <GlobalCreate />
          <QuickAdd />
          <NoteDrafts />
          <ShortcutGuide />
          <Celebrations />
          <Toasts />
        </TouchQuickViewProvider>
      </ShortcutsProvider>
    </ProtectedRoute>
  );
}

export default function TouchApp() {
  return (
    <Routes>
      <Route path="/login" element={<Login />} />
      <Route path="/register" element={<Register />} />
      <Route path="/" element={<Shell><TouchDashboard /></Shell>} />
      <Route path="/classes/:classId" element={<Shell><TouchClass /></Shell>} />
      <Route path="/assignments/:assignmentId" element={<Shell><TouchAssignment /></Shell>} />
      <Route path="/week" element={<Shell><TouchWeek /></Shell>} />
      <Route path="/day" element={<Shell><TouchDay /></Shell>} />
      <Route path="/setup" element={<Shell><SemesterSetup /></Shell>} />
      <Route path="/settings" element={<Shell><TouchSettings /></Shell>} />
      <Route path="/recordings" element={<Shell><Recordings /></Shell>} />
      <Route path="/recordings/:recordingId" element={<Shell><RecordingDetail /></Shell>} />
      <Route path="/record" element={<Shell><Record /></Shell>} />
      <Route path="/lectures/:classId/:date" element={<Shell><Lecture /></Shell>} />
      <Route path="/exams/:examId/guide" element={<Shell><StudyGuide /></Shell>} />
      <Route path="/notes" element={<Shell><Notes /></Shell>} />
      <Route path="/notes/:noteId" element={<Shell><Note /></Shell>} />
      <Route path="/handwriting/:pageId" element={<Shell><Handwriting /></Shell>} />
    </Routes>
  );
}
