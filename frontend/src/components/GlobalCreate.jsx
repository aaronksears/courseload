import { useState } from "react";
import { useNavigate } from "react-router-dom";
import { useData } from "../context/DataContext";
import { useShortcut } from "../lib/shortcuts";
import AssignmentFormModal from "./AssignmentFormModal";
import ClassFormModal from "./ClassFormModal";

// "New assignment" and "New class" from the keyboard, on any page.
export default function GlobalCreate() {
  const { classes, createClass, createAssignment } = useData();
  const navigate = useNavigate();
  const [open, setOpen] = useState(null); // "assignment" | "class"
  // On a class page, new assignments go to that class.
  const classId = window.location.pathname.match(/^\/classes\/([^/]+)/)?.[1];

  useShortcut("new-assignment", () => classes.length && setOpen("assignment"));
  useShortcut("new-class", () => setOpen("class"));

  return (
    <>
      <AssignmentFormModal
        open={open === "assignment"}
        onClose={() => setOpen(null)}
        classes={classes}
        defaultClassId={classes.some((c) => c.id === classId) ? classId : undefined}
        onSubmit={createAssignment}
      />
      <ClassFormModal
        open={open === "class"}
        onClose={() => setOpen(null)}
        onSubmit={async (payload) => {
          const c = await createClass(payload);
          navigate(`/classes/${c.id}`);
        }}
      />
    </>
  );
}
