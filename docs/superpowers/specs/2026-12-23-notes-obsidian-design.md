# Notes, synced both ways with Obsidian

Approved 2026-12-23.

**Why:** write class notes in CourseLoad or in Obsidian and see them in both, including on a
phone, and let Claude use them in study guides. Added beside the older one-way sync, which is
unchanged.

**Not goals:** syncing images and PDFs, an Obsidian plugin, sharing notes with family, or
running Obsidian on a server. The CourseLoad server already holds every note; the vault is a
normal folder on the Mac.

## Layout

One vault, new or existing. CourseLoad makes a folder per semester in it:

```
<Semester>/General/                                notes without a class
<Semester>/<Class>/Lecture notes/2027-01-06 Biology 210.md
<Semester>/<Class>/anything else.md                your own notes, in any subfolder
<Semester>/<Class>/CourseLoad/                     summaries and topics, one way
```

Loose files in a semester folder sync too, and show under General. Everything outside the
semester folders is never read, changed or sent.

## Rules

- **Lecture notes** are blank files made for each class meeting. When dates, days off or meeting
  days change, only blank ones are added or removed. Written ones stay on their own date.
- **Lecture numbers** are worked out, not put in file names, so links in Obsidian keep working.
- **Renames** of a class or semester move the folder, pictures and all. A deleted class's
  written notes move to General.
- **Clashes:** every save names the version it started from (`base_rev`). If both sides changed,
  the server's text stays and the other is kept beside it as "(other copy)".
- **Deleting:** notes can be restored for 30 days; files go to the Trash. More than 10 written
  notes gone at once, or a missing folder, pauses syncing and asks.
- **Claude** gets only notes ticked on a study guide, counted in the price shown first.
- **Limits:** `.md` files up to 1 MB. The Mac app has to be running for the vault to sync.

## Where it lives

| Part | Files |
|---|---|
| Rules and API | `backend/app/notes.py`, `routers/notes.py` |
| Web | `lib/notes.js`, `components/NoteEditor.jsx`, `pages/Notes.jsx`, `pages/Note.jsx` |
| Mac | `VaultEngine.swift` (one sync pass, no UI), `VaultSync.swift` (when to run it) |
| iPhone | `NoteStore.swift` (offline copy and saving), `Notes.swift` (screens) |

The server decides folders, names and clashes. Devices ask for changes after a number
(`GET /api/notes/changes?since=`), and send `POST`, `PATCH` and `DELETE`.

## Checks

`backend/tests/test_notes.py`, `frontend/tests/notes.test.mjs`, `mac/tools/vault-tests/run.sh`
and `ios/tools/note-tests/run.sh`. The last two start a throwaway server. The vault tests include
random edits on both sides that must end the same with no text lost.
