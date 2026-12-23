import { useEffect } from "react";
import { useAuth } from "../context/AuthContext";
import { sendDrafts } from "../lib/noteApi";

// Sends notes typed with no signal once there's a connection, whichever page is open.
export default function NoteDrafts() {
  const id = useAuth().user?.id;
  useEffect(() => {
    if (!id) return undefined;
    const go = () => sendDrafts(id);
    go();
    window.addEventListener("online", go);
    window.addEventListener("focus", go);
    return () => {
      window.removeEventListener("online", go);
      window.removeEventListener("focus", go);
    };
  }, [id]);
  return null;
}
