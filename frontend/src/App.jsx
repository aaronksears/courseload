import { Routes, Route } from "react-router-dom";
import Navbar from "./components/Navbar";
import OfflineBanner from "./components/OfflineBanner";
import ShortcutGuide from "./components/ShortcutGuide";
import GlobalCreate from "./components/GlobalCreate";
import Celebrations from "./components/Celebrations";
import QuickAdd from "./components/QuickAdd";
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

function Shell({ children }) {
  return (
    <ProtectedRoute>
      <ShortcutsProvider>
      <QuickViewProvider>
      <Navbar />
      <OfflineBanner />
      {children}
      <GlobalCreate />
      <QuickAdd />
      <ShortcutGuide />
      <Celebrations />
      </QuickViewProvider>
      </ShortcutsProvider>
    </ProtectedRoute>
  );
}

export default function App() {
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
    </Routes>
  );
}
