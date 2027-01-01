import { Routes, Route } from "react-router-dom";
import Navbar from "./components/Navbar";
import OfflineBanner from "./components/OfflineBanner";
import ShortcutGuide from "./components/ShortcutGuide";
import GlobalCreate from "./components/GlobalCreate";
import Celebrations from "./components/Celebrations";
import QuickAdd from "./components/QuickAdd";
import Toasts from "./components/Toasts";
import { ShortcutsProvider } from "./lib/shortcuts";
import { QuickViewProvider } from "./components/QuickView";
import ProtectedRoute from "./components/ProtectedRoute";
import Login from "./pages/Login";
import Register from "./pages/Register";
import Dashboard from "./pages/Dashboard";
import ClassDetail from "./pages/ClassDetail";
import AssignmentDetail from "./pages/AssignmentDetail";
import WeekPlanner from "./pages/WeekPlanner";
import DayPlanner from "./pages/DayPlanner";
import SemesterSetup from "./pages/SemesterSetup";
import Settings from "./pages/Settings";
import Recordings from "./pages/Recordings";
import RecordingDetail from "./pages/RecordingDetail";
import Record from "./pages/Record";
import Lecture from "./pages/Lecture";
import StudyGuide from "./pages/StudyGuide";
import Notes from "./pages/Notes";
import Note from "./pages/Note";
import Handwriting from "./pages/Handwriting";
import NoteDrafts from "./components/NoteDrafts";
import TouchApp from "./touch/TouchApp";
import { useLayout } from "./lib/layout";
import { useMacWindowColor } from "./lib/macApp";
import AndroidBridge from "./components/AndroidBridge";

function Shell({ children }) {
  return (
    <ProtectedRoute>
      <ShortcutsProvider>
      <QuickViewProvider>
      <Navbar />
      <OfflineBanner />
      <main>{children}</main>
      <GlobalCreate />
      <QuickAdd />
      <NoteDrafts />
      <ShortcutGuide />
      <Celebrations />
      <Toasts />
      </QuickViewProvider>
      </ShortcutsProvider>
    </ProtectedRoute>
  );
}

export default function App() {
  // Phones and tablets get their own screens (src/touch/); desktop is unchanged.
  const { touch } = useLayout();
  useMacWindowColor();
  if (touch) return <><AndroidBridge /><TouchApp /></>;
  return (
    <Routes>
      <Route path="/login" element={<Login />} />
      <Route path="/register" element={<Register />} />
      <Route path="/" element={<Shell><Dashboard /></Shell>} />
      <Route path="/classes/:classId" element={<Shell><ClassDetail /></Shell>} />
      <Route path="/assignments/:assignmentId" element={<Shell><AssignmentDetail /></Shell>} />
      <Route path="/week" element={<Shell><WeekPlanner /></Shell>} />
      <Route path="/day" element={<Shell><DayPlanner /></Shell>} />
      <Route path="/setup" element={<Shell><SemesterSetup /></Shell>} />
      <Route path="/settings" element={<Shell><Settings /></Shell>} />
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
