# Lecture Recordings, Part 1 (Server + Web) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Recordings, uploads, a transcription queue, transcripts, search, downloads and storage tools on the server, plus every web screen for them. This part is usable on its own with Voice Memo uploads. The Mac app (Part 2), the transcription engine (Part 3) and Claude summaries (Part 4) get their own plans.

**Architecture:** New SQLAlchemy models plus a SQLite FTS5 index. Two new routers: `recordings.py` (recordings, parts, audio, queue, downloads, storage) and `search.py`. Audio is stored under `DATA_DIR/recordings/<owner>/<part id>.<ext>`. All uploads (Mac app and browser) use one chunked-upload API, because the Cloudflare tunnel refuses single requests over 100 MB. The web app gets a Recordings page, a lecture page, a search box, and tabs on Settings and the class page.

**Tech Stack:** FastAPI 0.115, SQLAlchemy 2, SQLite FTS5, pytest + httpx TestClient; React 18, react-router 6, Tailwind, lucide-react, `node --test`.

**Spec:** `docs/superpowers/specs/2026-12-16-lecture-recording-design.md`

## Global Constraints

- Every endpoint requires a login (`auth.get_current_user`) and only touches the caller's own rows. Another user's id returns 404.
- Audio upload pieces are at most 16 MB each. A whole part is at most 1 GB.
- Accepted upload extensions: m4a, mp3, wav, aac, mp4, mov, caf, ogg, opus, webm, flac.
- Speaker names are a JSON object, for example `{"SPEAKER_00": "Professor"}`. Lines keep the raw speaker id.
- Important moments (`marks`) are a sorted JSON list of seconds on the recording's combined timeline.
- A part is "stale" when it has been `transcribing` with no progress report for 30 minutes. The next queue read puts it back to `waiting`.
- New UI uses the existing classes `card`, `btn-primary`, `input`, `label`, `segmented`, `font-display`, `text-ink`, and lucide icons.
- No new npm dependencies. New Python dev dependencies go only in `backend/requirements-dev.txt`.

## Review Focus

1. A search with quotes, dashes or a lone `*` must return results or an empty list, never a 500 (FTS5 syntax errors). Test in Task 6.
2. A re-sent upload piece (the network dropped after the server saved it) must be accepted without duplicating audio. Test in Task 4.
3. Deleting a recording or a term's audio must remove the files on disk and leave transcripts intact for the term delete. Tests in Tasks 3 and 8.
4. Seeking must work in Safari, which requires HTTP Range responses. Test in Task 4.
5. A part with no class (one-off session) must still appear in storage totals, under "No class". Test in Task 8.

---

### Task 1: Test harness

**Files:**
- Create: `backend/requirements-dev.txt` (`pytest`, `httpx`)
- Create: `backend/tests/conftest.py`
- Test: `backend/tests/test_harness.py`

**Interfaces:**
- Produces fixtures: `client` (TestClient signed in as user "alice"), `other_client` (signed in as "bob"), `make_class(client, **fields) -> dict`.

- [ ] Step 1: `conftest.py` sets `DATA_DIR` to a fresh temp dir **before** importing `app.main`, registers and logs in users through `/api/auth/register` and `/api/auth/login`.
- [ ] Step 2: `test_harness.py::test_login_works` GETs `/api/classes` and expects 200 and `[]`.
- [ ] Step 3: Run `cd backend && python -m pytest -q`. Expected: all tests pass, including the existing study plan tests.
- [ ] Step 4: Commit.

### Task 2: Models, migrations and the search index

**Files:**
- Modify: `backend/app/models.py`, `backend/app/database.py`
- Test: `backend/tests/test_recording_models.py`

**Interfaces:**
- Produces models:
  - `Recording(id, owner_id, class_id|None, title, kind="lecture", date: Date, speaker_names: Text JSON "{}", marks: Text JSON "[]", summary_status="none", summary_md="", summary_instructions="", created_at, parts: relationship ordered by started_at, cascade delete)`
  - `RecordingPart(id, recording_id, owner_id, started_at: DateTime, duration_sec: Float=0, source="upload"|"mac", original_name, content_type, ext, size=0, chunks_received=0, status="recording"|"waiting"|"transcribing"|"transcribed"|"failed", progress=0, error="", claimed_at, progress_at, processing_sec, words, speakers, audio_deleted_at, created_at, lines: relationship cascade delete)`
  - `TranscriptLine(id: Integer autoincrement, part_id, idx, start: Float, end: Float, speaker, text)`
  - `User` gains `anthropic_api_key=""`, `summary_instructions=""`, `credit_warn_below: Float=2.0`. `ClassModel` gains `summary_instructions=""`. Add these to `run_light_migrations()` the same way as the existing columns.
- Produces: an FTS5 table `transcript_fts(text, content='transcript_lines', content_rowid='id')` with insert and delete triggers, created in `run_light_migrations()`.
- Produces: `recordings_dir(owner_id) -> str` in `app/recording_files.py`, and an `after_delete` listener on `RecordingPart` that removes its audio file, like `files.py` does.

- [ ] Step 1: Tests: `test_fts_finds_inserted_line` (insert a line, `SELECT rowid FROM transcript_fts WHERE transcript_fts MATCH 'mitochondria'` returns it) and `test_deleting_recording_deletes_parts_lines_and_file`.
- [ ] Step 2: Run them. Expected: FAIL.
- [ ] Step 3: Implement.
- [ ] Step 4: Run all backend tests. Expected: PASS.
- [ ] Step 5: Commit.

### Task 3: Recordings API

**Files:**
- Create: `backend/app/routers/recordings.py`; Modify: `backend/app/schemas.py`, `backend/app/main.py`
- Test: `backend/tests/test_recordings_api.py`

**Interfaces:**
- `POST /api/recordings` body `{class_id?, title, kind, date}` -> `RecordingOut`
- `GET /api/recordings?class_id=&term=` -> `list[RecordingSummaryOut]` (no lines), newest date first. `term` filters by the class's term; `term=none` means no class.
- `GET /api/recordings/{id}` -> `RecordingOut` with `parts` (each with `lines`), `speaker_names` and `marks` as parsed JSON.
- `PATCH /api/recordings/{id}` body any of `{title, class_id, kind, date, speaker_names, marks}` -> `RecordingOut`. Marks are sorted and de-duplicated.
- `DELETE /api/recordings/{id}` -> `{ok: true}`
- `RecordingSummaryOut`: id, class_id, title, kind, date, duration_sec (sum of parts), status (the "least done" part status: failed > recording > transcribing > waiting > transcribed), parts_count, summary_status.
- Helper `get_owned_recording(id, db, user)` raises 404.

- [ ] Step 1: Tests: create then get; list filtered by class and by term; `other_client` gets 404 for alice's recording; PATCH speaker names round-trips; PATCH marks `[30, 5, 30]` returns `[5, 30]`; delete removes the audio file.
- [ ] Step 2-4: Fail, implement, pass.
- [ ] Step 5: Commit.

### Task 4: Parts, chunked upload and audio streaming

**Files:**
- Modify: `backend/app/routers/recordings.py`, `backend/app/schemas.py`
- Test: `backend/tests/test_parts_upload.py`

**Interfaces:**
- `POST /api/recordings/{id}/parts` body `{source, original_name, content_type, started_at?}` -> `PartOut` (status `recording`). Rejects an unknown extension with 400.
- `PUT /api/parts/{id}/chunks/{index}` raw body. Index must equal `chunks_received` (append) or `chunks_received - 1` (a re-send: the server returns 200 without appending, as long as the size matches the last piece). Any other index returns 409 with `{"detail": ..., "expected": chunks_received}`. Over 16 MB returns 413. A total over 1 GB returns 413.
- `POST /api/parts/{id}/finish` body `{duration_sec?}` -> `PartOut` with status `waiting`.
- `GET /api/parts/{id}/audio` with optional `download=1`. Supports `Range: bytes=a-b` with a 206 and `Content-Range`. Implemented by hand with a generator, because Starlette 0.38 `FileResponse` ignores Range.

- [ ] Step 1: Tests: upload three pieces and the file equals their concatenation; a re-sent last piece is not duplicated; a skipped index gives 409 with `expected`; `Range: bytes=2-5` gives 206 with 4 bytes; `.exe` gives 400.
- [ ] Step 2-4: Fail, implement, pass.
- [ ] Step 5: Commit.

### Task 5: Transcription queue (used by the Mac engine)

**Files:**
- Modify: `backend/app/routers/recordings.py`
- Test: `backend/tests/test_queue.py`

**Interfaces:**
- `GET /api/engine/queue` -> `list[QueueItemOut]`: waiting and transcribing parts, oldest first, with recording title, class name, duration and size. Resets stale claims first.
- `POST /api/parts/{id}/claim` -> `PartOut` (409 unless `waiting`). Sets `claimed_at` and `progress_at`.
- `POST /api/parts/{id}/progress` body `{progress: 0-100}`.
- `POST /api/parts/{id}/transcript` body `{lines: [{start, end, speaker, text}], processing_sec, duration_sec?}` replaces the part's lines, sets words and speakers counts, and sets status `transcribed`.
- `POST /api/parts/{id}/fail` body `{error}`; `POST /api/parts/{id}/retry` sets `waiting` and clears the error.

- [ ] Step 1: Tests: finished upload shows in the queue; claim twice gives 409; transcript makes the lines searchable through FTS and the status `transcribed`; a claim older than 30 minutes with no progress goes back to `waiting`; retry after fail.
- [ ] Step 2-4: Fail, implement, pass.
- [ ] Step 5: Commit.

### Task 6: Search

**Files:**
- Create: `backend/app/routers/search.py`; Modify: `backend/app/main.py`
- Test: `backend/tests/test_search.py`

**Interfaces:**
- `GET /api/search?q=` -> `{assignments: [{id, title, class_id, due_date, type}], lectures: [{recording_id, part_id, title, class_id, date, start, speaker, snippet}]}`. At most 20 of each. An empty or whitespace query returns empty lists.
- Lecture start times are on the recording's combined timeline (the durations of earlier parts are added).
- FTS query: split on whitespace, drop characters other than letters, digits and apostrophes, wrap each word in double quotes, add `*` to the last word for prefix matching, and join with spaces. Snippets come from FTS5 `snippet()` with `[` and `]` around hits.
- Assignments: case-insensitive LIKE on title and description, owner only.

- [ ] Step 1: Tests: finds a lecture line and an assignment; the query `"cell -wall *` returns 200; bob never sees alice's results; a prefix like `mitoch` matches.
- [ ] Step 2-4: Fail, implement, pass.
- [ ] Step 5: Commit.

### Task 7: Transcript downloads

**Files:**
- Create: `backend/app/transcript_export.py`; Modify: `backend/app/routers/recordings.py`
- Test: `backend/tests/test_export.py`

**Interfaces:**
- `to_text(recording, speaker_names) -> str`: one line per transcript line, `[mm:ss] Name: text` (`h:mm:ss` past an hour), combined timeline, with a `--- Recording resumed ---` line between parts.
- `to_srt(recording, speaker_names) -> str`: numbered cues, `HH:MM:SS,mmm --> HH:MM:SS,mmm`, text `Name: text`.
- `GET /api/recordings/{id}/transcript.txt`, `/transcript.srt`, `/summary.md` as attachments named `<class> <date> <title>.<ext>`.

- [ ] Step 1: Tests with two parts: text output has the resumed line and shifted times; the SRT's first cue is `1\n00:00:01,500 --> 00:00:04,000\nProfessor: Hello`.
- [ ] Step 2-4: Fail, implement, pass.
- [ ] Step 5: Commit.

### Task 8: Storage by term

**Files:**
- Modify: `backend/app/routers/recordings.py`
- Test: `backend/tests/test_storage.py`

**Interfaces:**
- `GET /api/recordings/storage` -> `[{term, bytes, parts, deleted_parts}]`; a recording with no class counts under `"No class"`.
- `GET /api/recordings/storage/audio.zip?term=` streams a ZIP (stored, not compressed) built in a temp file under `DATA_DIR/tmp`, with files named `<class>/<date> <title> (part n).<ext>`.
- `DELETE /api/recordings/storage/audio?term=` deletes those audio files, sets `audio_deleted_at`, and keeps lines and summaries.

- [ ] Step 1: Tests: totals by term including "No class"; the zip lists the expected names; after the delete the files are gone, the lines remain, and `/api/parts/{id}/audio` returns 410.
- [ ] Step 2-4: Fail, implement, pass.
- [ ] Step 5: Commit.

### Task 9: Front-end helpers

**Files:**
- Create: `frontend/src/lib/recordings.js`; Modify: `frontend/package.json` (the test script runs every `tests/*.test.mjs`)
- Test: `frontend/tests/recordings.test.mjs`

**Interfaces:**
- `formatTimestamp(sec) -> "m:ss" | "h:mm:ss"`
- `timeline(parts) -> [{partId, offset, duration}]`; `toPartTime(timeline, t) -> {partId, offset}`; `toGlobalTime(timeline, partId, offset) -> number`
- `activeLineIndex(lines, t) -> number` (binary search on start; -1 before the first)
- `guessClassForTime(classes, date: Date) -> classId|null`: a class whose `meeting_days` includes that weekday (M T W R F S U letters) and whose start to end time contains the time, allowing 15 minutes either side; archived classes are skipped.
- `speakerName(names, id) -> string`: the saved name, else "Speaker N" (N = number in the id + 1).
- `uploadInPieces(file, partId, {onProgress, pieceSize = 8 MB}) -> Promise`: sends each piece with `PUT /parts/{id}/chunks/{i}`, retries a piece 3 times, and follows `expected` on a 409.
- `KINDS = [{value:"lecture",label:"Lecture"},{value:"review",label:"Review"},{value:"other",label:"Other"}]`

- [ ] Step 1: Tests for each pure function, including `guessClassForTime` for a MWF 10:00-10:50 class at Wednesday 10:05 and Thursday 10:05, and `activeLineIndex` before the first line.
- [ ] Step 2-4: Fail, implement, pass (`npm test`).
- [ ] Step 5: Commit.

### Task 10: Settings and class page tabs

**Files:**
- Create: `frontend/src/components/Tabs.jsx` (`<Tabs tabs={[{id,label,icon}]} value onChange />`, uses the `segmented` pill style)
- Modify: `frontend/src/pages/Settings.jsx`, `frontend/src/pages/ClassDetail.jsx`

**Interfaces:**
- The Settings tab is in the URL hash. Tabs: `appearance` (Layout, Appearance, Shortcuts), `assignments` (Templates, School sync, Spreadsheet import), `recordings` (filled in Task 13), `account` (profile, new semester link, Install, Change password, Updates). Existing card hashes such as `#shortcuts` open the tab that holds that card and then scroll to it.
- The class page tab is in `?tab=`: `assignments` (the current content), `recordings`, `info`.

- [ ] Step 1: Implement. Verify with `npm run build` and by opening `/settings#shortcuts` and `/classes/<id>?tab=recordings` in the browser.
- [ ] Step 2: Commit.

### Task 11: Recordings page and upload

**Files:**
- Create: `frontend/src/pages/Recordings.jsx`, `frontend/src/components/RecordingList.jsx`, `frontend/src/components/UploadRecording.jsx`
- Modify: `frontend/src/App.jsx`, `frontend/src/components/Navbar.jsx` (a "Recordings" link with the `AudioLines` icon), `frontend/src/touch/TouchApp.jsx`, `frontend/src/touch/TouchShell.jsx`

**Interfaces:**
- `RecordingList({classId?, term?})`: rows with the class color dot, title, date, duration and a status pill (Waiting, Transcribing n%, Ready, Failed). It polls every 15 seconds while any row is waiting or transcribing.
- `UploadRecording({open, onClose, recordingId?})`:
  - Pick a file.
  - The class and date are guessed with `guessClassForTime(file.lastModified)`. The title defaults to "<class> lecture".
  - Choose "New recording" or "Add to an existing recording from that day".
  - Create the part, call `uploadInPieces` with a progress bar, then finish.
  - The duration comes from an `<audio>` element's metadata when the browser can read it, else 0.
- Routes: `/recordings` and `/recordings/:recordingId` in both the desktop and touch apps.

- [ ] Step 1: Implement. Verify by uploading a short m4a in the browser and seeing it listed as Waiting.
- [ ] Step 2: Commit.

### Task 12: Lecture page

**Files:**
- Create: `frontend/src/pages/RecordingDetail.jsx`, `frontend/src/components/LecturePlayer.jsx`, `frontend/src/components/TranscriptView.jsx`

**Interfaces:**
- `LecturePlayer({parts, marks, seekRef})`:
  - one `<audio>` element that switches source between parts and moves on to the next part at the end
  - play/pause, back and forward 15 seconds, speed 1, 1.25, 1.5, 2
  - a scrubber over the combined timeline with mark ticks and a part-break tick
  - the space bar toggles play when no input has focus
  - `seekRef.current(t)` seeks and plays
  - it stays in view (`sticky top-16`)
  - parts whose audio was deleted show "Audio removed" and are skipped
- `TranscriptView({recording, currentTime, onSeek, onRenameSpeaker})`:
  - lines grouped into runs by speaker, with a timestamp per line
  - the active line is highlighted and scrolled into view only while playing and the user hasn't scrolled in the last 5 seconds
  - clicking a line calls `onSeek(globalStart)`
  - clicking a speaker name opens an inline rename that applies everywhere
  - lines near a mark get a star
- Page:
  - header with title (editable), class, date, kind, duration and status
  - "Add audio" (`UploadRecording` with `recordingId`)
  - Download menu: audio per part, transcript .txt or .srt, summary .md (disabled until one exists)
  - "Important moments" chips that seek, with a remove (x) on each
  - a placeholder summary card, "Summaries arrive in a later update"
  - delete with a confirmation in the page (never a browser dialog)
  - opening `/recordings/:id?t=123` seeks to 123 seconds

- [ ] Step 1: Implement. Verify in the browser with a recording whose transcript was posted through the queue API by a test script (`backend/scripts/fake_transcript.py <part id>`, which posts placeholder lines; kept for development).
- [ ] Step 2: Commit.

### Task 13: Planner icon, Settings Recordings tab, search box

**Files:**
- Create: `frontend/src/components/SearchBox.jsx`, `frontend/src/components/RecordingStorageCard.jsx`
- Modify: `frontend/src/pages/DayPlanner.jsx`, `frontend/src/touch/TouchDay.jsx`, `frontend/src/components/Navbar.jsx`, `frontend/src/pages/Settings.jsx`, `frontend/src/lib/shortcuts.jsx`

**Interfaces:**
- Class meeting blocks on the daily planner show a small `Mic` icon linking to the recording when one exists for that class on that date (one `GET /api/recordings` per visible week, matched by class and date).
- `SearchBox`:
  - a search icon in the navbar that expands to a field, with the shortcut `/` (added to the shortcut list and guide)
  - waits 250 ms after typing before searching
  - a dropdown grouped into Assignments and Lectures, with hits shown in bold
  - Enter or click opens the assignment, or the lecture at `?t=`
  - Esc closes
- `RecordingStorageCard` in the Settings Recordings tab:
  - one row per term showing size and parts
  - a "Download audio" link to the zip
  - "Delete audio": a confirmation in the card warns it can't be undone and suggests downloading first

- [ ] Step 1: Implement. Verify in the browser: search finds a lecture line and an assignment and opens the lecture at the right time, and the storage card lists the uploaded test file.
- [ ] Step 2: Commit.

### Task 14: Final check

- [ ] Run `cd backend && python -m pytest -q` and `cd frontend && npm test && npm run build`. Expected: everything passes.
- [ ] Run the app locally, click through every new screen on desktop and phone widths, and take screenshots for Aaron into `/mnt/project-files/lecture-recording/screenshots/`.
- [ ] Commit any fixes, then push to a branch so Aaron can review.
