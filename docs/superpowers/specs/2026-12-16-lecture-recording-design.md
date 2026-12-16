# Lecture recording, transcripts and summaries: design

Status: draft for Aaron's review (revision 2). Nothing is built yet.
Date: 2026-12-16

## What it is and why

Aaron wants to record scheduled lectures and one-off sessions (reviews, study groups) on his MacBook, then later read:

- the full transcript, with speaker labels so the professor can be told apart from people sitting nearby, and
- an AI summary of the parts that matter most.

He wants everything to live in CourseLoad, to run locally wherever possible, to get the best quality transcripts and summaries, and to spend as little money as possible.

## Goals

- Record from a CourseLoad Mac app with one press, with a live mic level, a timer, Pause, Mark important and Stop.
- Tie each recording to a class (and a date). A one-off session can belong to a class or to none.
- Upload a Voice Memo (or any audio or video file) from the web app or phone as a backup way in.
- Let one class period hold several recordings (parts), for when a recording has to be stopped and restarted.
- Pick which microphone to record from.
- Transcribe locally on the MacBook Pro with speaker labels, at no cost.
- Summarize with Claude Sonnet 5.5, only when Aaron presses a button, using instructions he can edit.
- Read everything in CourseLoad: summary, important moments, full transcript. Tapping a line plays the audio from that point.
- Search across assignments, transcripts and summaries.
- Show Claude usage and estimated credit left, and warn before credit runs out.
- Download a lecture's audio, transcript and summary individually.
- Organize Settings and the class page into tabs, since both are getting long.
- Keep audio on the server for the semester, then download a backup and delete it.

## Non-goals (for now)

- Recording inside the iPhone home-screen app. iOS mutes the microphone when the screen locks, so the phone path is Voice Memos plus upload.
- Recognizing the professor's voice automatically in later lectures. Aaron renames speakers on each lecture.
- Live transcription during class.
- Automatic summaries. Summaries only start from the button.
- Cloud transcription.

## Anti-goals (things that would make this a failure even if it works)

- Losing a lecture because of a crash, a dead battery or a dropped connection.
- Surprise charges. Claude spending is capped by prepaid credit with auto-reload off.
- Slowing down CourseLoad itself. The server only stores and serves. All heavy processing happens on the MacBook.
- Overheating the Mac mini, which has a broken fan header. It runs no part of this.

## Approaches considered

**Where recording happens**
- Browser (web app on the laptop or phone): the least work, but iPhone recording stops when the screen locks, and there are no global shortcuts or notifications.
- **Mac app (chosen):** CourseLoad in its own window with a native recorder underneath. It keeps recording when the window is in the background, supports global shortcuts and notifications, and runs the transcription engine.

**Where transcription runs**
- Proxmox server: 15 of 16 GB of RAM is already given to VMs, and the CPU is slow for large models.
- Mac mini: has spare power, but sustained load is risky with the manually controlled fan.
- **MacBook Pro M1 Pro (chosen):** the strongest chip, working fans, and it is the recording device anyway. The cost is that processing waits until the MacBook is awake.

**Who writes the summary**
- Local model (for example a Qwen model of about 8 to 14B parameters, run by Ollama on the MacBook): free, but noticeably weaker than Claude, and it sometimes states things that weren't said.
- Claude Haiku 5.5: under $1 a semester, but less sharp.
- **Claude Sonnet 5.5 through the Batch API (chosen):** about 3 cents per lecture hour at the half-price batch rate, roughly $5 to $7 for a heavy semester of about 225 lecture hours. Only the transcript text is sent, never the audio.

## How it works, start to finish

1. **Record.** In the Mac app, Aaron picks the class (it suggests the one meeting now) and presses Record. Audio is saved on the MacBook and uploaded to the server in pieces while recording.
2. **Transcribe.** After Stop, the Mac app's engine transcribes and labels speakers. It runs only when the MacBook is plugged in or above 40% battery, and one recording at a time. Voice Memos uploaded from anywhere join the same queue.
3. **Read.** The transcript appears on the lecture's page in CourseLoad. Aaron renames "Speaker 1" to "Professor" and so on.
4. **Summarize (optional, by button).** "Summarize with Claude" sends the transcript, speaker names, important moments and Aaron's instructions to Anthropic. The summary arrives a few minutes later and is saved with the lecture.
5. **Backup path.** If the Mac app wasn't used, upload the file (from the phone or any browser) on the Recordings page or on a lecture's page. It joins the same transcription queue and is processed the next time the MacBook is awake.
6. **End of semester.** Download the semester's audio as one file, copy it to the storage server, then delete the audio. Transcripts and summaries stay.

## The parts

### 1. Server (existing CourseLoad backend)

New data:
- **Recording** (one class period or session): owner, class (optional), title, kind (lecture, review, other), date, speaker names, important moments, summary status and text, the instructions used, and the summary's token counts and cost.
- **Recording part** (one continuous piece of audio; a recording has one or more): start time, duration, audio file details, source (Mac app or upload, with the original file name), status (recording, waiting, transcribing with progress, transcribed, failed with a reason), transcription stats (audio length, processing time, words, speakers found), and when the audio was deleted.
- **Transcript lines**: part, start and end time, speaker, text.
- **Claude usage log**: one row per summary request with input and output tokens, cost, and date. Plus credit top-ups that Aaron enters (amount and date). A full-text search index (SQLite FTS5) over the lines and the summaries.
- **Per-user settings**: Anthropic API key (write-only in the UI: it can be replaced but never shown again) and default summary instructions.
- **Per-class**: optional summary instructions that override the default.

New endpoints:
- Create a recording or add a part to one, upload audio pieces, mark a part finished, and upload a whole file (Voice Memo path). Large files go up in pieces of about 10 MB, because the Cloudflare tunnel refuses single uploads over 100 MB.
- Queue for the Mac engine: list recordings waiting for transcription, claim one, report progress, post the finished transcript, report a failure.
- Read and edit: list (by class, by term), get one with its transcript, rename speakers, add or remove important moments, delete.
- Stream audio with range requests, so seeking works.
- Summarize: start a summary with the saved or one-off instructions. A background task checks the batch every few minutes and stores the result.
- Search across assignments, transcripts and summaries.
- Downloads: a part's original audio, the transcript (plain text, or subtitles with timestamps), and the summary (Markdown).
- Usage: totals and history for Claude spending and local transcription.
- Storage: usage by term, download a term's audio as one zip, delete a term's audio.

Audio is stored in the existing data folder (`data/recordings/<user>/`), next to uploads. That puts it in the same Docker volume and backups. The 256 MB memory limit is fine because uploads stream to disk and the server does no audio processing.

### 2. CourseLoad web app (desktop and touch layouts)

- **Recordings page**: all recordings, filtered by class and term, with an "Upload recording" button that works on the phone too. Upload accepts any common audio or video file (m4a, mp3, wav, aac, mp4, mov). After choosing the file, Aaron picks the class and date. Both are guessed from the file's recording time and his class schedule. He can also choose to add it as another part of an existing recording.
- **Lecture page**:
  - header with class, date, duration and status
  - an "Add audio" button that uploads a file as another part of this recording
  - an audio player that stays in view: play and pause, skip 15 seconds, speed (1x, 1.5x, 2x), and a full-length scrubber with important moments marked on it. Parts play back to back as one timeline, with a marker where the recording restarted. The space bar pauses.
  - Download buttons for the audio, the transcript and the summary
  - a summary card with a "Summarize with Claude" button, and "Re-summarize" with editable instructions
  - "Important moments" chips that jump to each mark
  - the full transcript with speaker labels (click a label to rename that speaker everywhere) and timestamps; tapping a line moves the player there and keeps playing from that point until paused (it does not stop at the end of the line), and the current line is highlighted during playback.
- **Class page**, organized into tabs: Assignments, Recordings, and Class info.
- **Daily planner**: class meeting blocks show a small mic icon when a recording exists, linking to it.
- **Search**: a search box in the top bar, also opened with a keyboard shortcut. Results are grouped into Assignments and Lectures. Lecture results show the matching line with the lecture and time, and open the lecture at that point.
- **Settings, organized into tabs:**
  - Appearance: appearance, layout, shortcuts
  - Assignments: templates, school sync, spreadsheet import
  - Recordings: summary instructions, Mac app, storage (space used by term, download the term's audio, delete it)
  - Claude usage: the API key, credit and usage stats (below)
  - Account and app: password, install, app updates
- **Claude usage tab**:
  - Estimated credit left, shown as a gauge. Anthropic doesn't offer a way for apps to read the real balance with a normal API key, so CourseLoad estimates it: Aaron enters each top-up, and CourseLoad subtracts the exact cost of every summary, which it calculates from the token counts Anthropic returns.
  - Spending by month and by class, cost and tokens per summary, and averages.
  - Local transcription stats: hours recorded, hours transcribed, words, and speed compared with real time.
  - A warning banner (and a Mac notification) when the estimate drops under a limit he sets, such as $2. If Anthropic ever refuses a summary because the credit ran out, the lecture page says so with a link to add credit, and the summary can be retried.
- **Mac app only**: a "Record" item in the navigation and a Record button on today's class blocks. These only appear when CourseLoad is opened in the Mac app.

Every new screen uses the existing theme, palettes, fonts and components, so the recorder looks like the rest of CourseLoad.

### 3. Mac app

- A Swift app that shows Aaron's real CourseLoad site in its own window and signs in with the same login. Any update installed with the Update button shows up automatically.
- A native recorder underneath, controlled from the Record page through a small bridge. It reports the mic level, records mono AAC, keeps the Mac awake while recording, and uploads pieces as it goes.
- **Microphone picker** on the Record page: built-in mic, USB or other connected mics. It remembers the last one, and the level meter shows the selected mic. If a mic is unplugged mid-recording, the app ends that part and continues on the built-in mic as a new part.
- **Restarting:** pressing Record for a class that already has a recording today asks "Add as part 2 of today's BIO 210 lecture, or start a new recording?" If the app or Mac crashed, the next launch finds the unfinished audio on disk, uploads it as a part, and offers to continue.
- A menu-bar icon that shows recording status and the transcription queue, with Start, Pause, Mark important and Stop.
- A **transcription queue** panel on the Record page (and in the menu bar): each waiting or running item with its progress, Retry for failures, and "Process now" to override the battery rule once.
- Global shortcuts for Mark important and Pause.
- A notification when a scheduled class starts ("BIO 210 starts now. Record?") and when a transcript is ready.
- A transcription engine that runs Whisper large-v3-turbo on the Apple chip, with speaker labels from pyannote. It follows the battery rule and processes one recording at a time.
- First-run setup: the CourseLoad address, microphone permission, and a one-time model download of about 2 GB. Speaker labels need a free Hugging Face account to accept the model's terms.
- Built on Aaron's Mac from a `mac/` folder in the same repository, with Swift Package Manager and Apple's free Command Line Tools (no full Xcode needed). No paid Apple developer account: the app is opened with right-click > Open the first time.
- **Updates:** most changes are to CourseLoad itself, which the window shows live, so the usual push and Update button covers them with no Mac app rebuild. Only changes to the recorder, engine or menu bar need a new Mac app. For those, the Mac app compares its own version with the server's, shows "Mac app update available", and an Update button rebuilds it from Aaron's local copy of the repository and relaunches it (about a minute). It won't update while recording or transcribing.

### 4. Claude summaries

- Model: Claude Sonnet 5.5, sent through the Message Batches API (half price; usually done in minutes, at most 24 hours). Uses Anthropic's official Python library on the server.
- What it receives: the instructions (class override, else the default, else a one-off text from Re-summarize), the transcript with speaker names and timestamps, and the important moments marked inline.
- Each request's token counts and cost are saved for the usage tab.
- Default instructions: key points in order, terms and definitions, anything said about exams, assignments or deadlines, and every moment marked important.
- The summary is saved as Markdown with timestamps that link back into the transcript.
- Aaron's setup: create an account at console.anthropic.com (separate from the Claude chat subscription), add prepaid credit with auto-reload off, create an API key, and paste it into Settings.

## Storage

| What | Size |
|---|---|
| Audio, AAC mono at 48 kbps | about 22 MB per hour |
| Heavy semester, about 225 hours | about 5 GB of audio |
| Transcript text | about 60 KB per hour, a few MB per semester |
| On the MacBook | about 2 GB of models, plus a local audio copy until the server confirms the upload |

The ~20 GB server disk holds a semester comfortably. Audio is deleted after the end-of-semester backup.

## Calls made by Claude (change any of these)

- Audio format: AAC at 48 kbps instead of the Opus format mentioned earlier. It records natively on the Mac and plays in every browser without converting on the server.
- The Anthropic API key is stored per user, in case other people in the household use CourseLoad.
- A recording that fails to transcribe stays in the queue with a Retry button. It is never deleted automatically.
- The Mac app keeps its local copy of each recording until the server has the full file.

## Notes

- If the MacBook lid closes, the Mac sleeps and recording stops. The app warns about this when recording starts.
- Some schools and professors require permission to record lectures. Worth checking each class's policy.

## Build order (after approval)

1. Server: data model, uploads, queue, transcript storage, search, storage tools.
2. Web app: Settings and class page tabs, Recordings page, lecture page, planner icons, search, downloads.
3. Mac app: window, recorder, menu bar, shortcuts, notifications.
4. Transcription engine in the Mac app.
5. Claude summaries and the usage tab.

Steps 1 and 2 are usable on their own: Voice Memo upload works first, and transcription follows once the Mac app exists.
