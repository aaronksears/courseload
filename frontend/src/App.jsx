import { Routes, Route } from "react-router-dom";
import Navbar from "./components/Navbar";
import OfflineBanner from "./components/OfflineBanner";
import { QuickViewProvider } from "./components/QuickView";
import ProtectedRoute from "./components/ProtectedRoute";
import Login from "./pages/Login";
import Register from "./pages/Register";
import Dashboard from "./pages/Dashboard";
import ClassDetail from "./pages/ClassDetail";
import AssignmentDetail from "./pages/AssignmentDetail";
import WeekPlanner from "./pages/WeekPlanner";
import Settings from "./pages/Settings";

function Shell({ children }) {
  return (
    <ProtectedRoute>
      <QuickViewProvider>
      <Navbar />
      <OfflineBanner />
      {children}
      </QuickViewProvider>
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
      <Route path="/settings" element={<Shell><Settings /></Shell>} />
    </Routes>
  );
}
