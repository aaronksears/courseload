import { useState } from "react";
import { LayoutTemplate, Plus, ListChecks } from "lucide-react";
import { useData } from "../context/DataContext";
import { typeInfo } from "../lib/constants";
import { STARTER_TEMPLATES } from "../lib/templates";
import TemplateFormModal from "./TemplateFormModal";

// Settings card listing your assignment templates.
export default function TemplatesCard() {
  const { templates, createTemplate, updateTemplate, deleteTemplate } = useData();
  const [editing, setEditing] = useState(null); // template, or {} for a new one
  const unused = STARTER_TEMPLATES.filter((s) => !templates.some((t) => t.name.toLowerCase() === s.name.toLowerCase()));

  return (
    <div id="templates" className="card scroll-mt-24 p-6">
      <div className="mb-1 flex flex-wrap items-center justify-between gap-3">
        <h2 className="flex items-center gap-2 font-display text-xl text-ink">
          <LayoutTemplate size={17} /> Assignment templates
        </h2>
        <button className="btn-ghost !py-2" onClick={() => setEditing({})}>
          <Plus size={15} /> New template
        </button>
      </div>
      <p className="mb-4 text-sm text-ink/60">
        Save a setup you use a lot, like a lab report with its usual steps. Pick it at the top of the new-assignment form.
      </p>

      {templates.length > 0 && (
        <ul className="mb-4 grid gap-2 sm:grid-cols-2">
          {templates.map((t) => {
            const info = typeInfo(t.type);
            return (
              <li key={t.id}>
                <button
                  onClick={() => setEditing(t)}
                  className="sheen flex w-full items-center gap-3 rounded-2xl border border-line bg-surface p-3 text-left transition hover:-translate-y-px hover:shadow-card"
                >
                  <span className="flex h-9 w-9 flex-shrink-0 items-center justify-center rounded-full" style={{ backgroundColor: info.soft, color: info.color }}>
                    <info.icon size={16} />
                  </span>
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-semibold text-ink">{t.name}</span>
                    <span className="flex items-center gap-1 text-xs text-ink/55">
                      {info.label}
                      {t.subtasks.length > 0 && (
                        <>
                          {" · "}
                          <ListChecks size={12} /> {t.subtasks.length} steps
                        </>
                      )}
                    </span>
                  </span>
                </button>
              </li>
            );
          })}
        </ul>
      )}

      {unused.length > 0 && (
        <div>
          <p className="label">{templates.length ? "More ideas" : "Start with one of these"}</p>
          <div className="flex flex-wrap gap-2">
            {unused.map((s) => (
              <button
                key={s.name}
                onClick={() => setEditing(s)}
                className="inline-flex items-center gap-1.5 rounded-full border border-dashed border-ink/25 px-3.5 py-1.5 text-sm font-semibold text-ink/70 transition hover:border-ink/40 hover:text-ink"
              >
                <Plus size={14} /> {s.name}
              </button>
            ))}
          </div>
        </div>
      )}

      <TemplateFormModal
        open={!!editing}
        onClose={() => setEditing(null)}
        initial={editing}
        onSubmit={(payload) => (editing?.id ? updateTemplate(editing.id, payload) : createTemplate(payload))}
        onDelete={async (id) => {
          await deleteTemplate(id);
          setEditing(null);
        }}
      />
    </div>
  );
}
