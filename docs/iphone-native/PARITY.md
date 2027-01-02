# Parity checklist: web, Mac, iPhone, Android and Windows

When you add or change a feature, find its row and update every app it belongs
in, or note here why one app doesn't have it. "—" means the app doesn't do this
on purpose.

The iPhone column covers the iPad too: the same app, with wider layouts where
there's room (Week in two columns, Day beside its timeline, the concept map
beside the topic's detail, big sheets page-sized).

The iPhone and iPad app has two styles, picked in **Settings > Appearance > Style**; both do everything in the iPhone column.
Liquid Glass's pages are listed in [design-b.md](../design-b.md).

The Mac app has the same two styles, picked in **View > Style**. Classic (A) is the website in a window; Liquid Glass (B) is
native and does everything Classic does. "B:" in the Mac column says where B differs or where to find it; where a
row only says "Web window", B has its own native version. [design-b.md](../design-b.md) lists every feature.

The Android app shows the website's phone layout, so a change to the web app reaches
it without a new build. "Web page" means exactly that. Its Record tab, tab bar, digest
and updates are native (see [android.md](../android.md)). Its **New** style has native pages for
everything, listed in [design-b.md](../design-b.md#android); the column below describes Classic.

The Windows app is native and has only the new design. "Yes" means it has the feature, laid out like the Mac's B
(see [windows.md](../windows.md)).

| Feature | Web | iPhone | Mac app | Android | Windows |
|---|---|---|---|---|---|
| Sign in | Login | Sign-in screen (one-year token) | Its own sign-in | Its own sign-in screen (one-year token, also signs in the web pages) | Its own sign-in |
| Create or request an account | Register | — (ask on the web) | B: on its sign-in page | Request an account, on the sign-in screen | Opens the website |
| Approve or decline account requests (owner) | Settings > Account and family, dot on the Settings button | Settings > Family and account requests | Web window; B: Settings > Account and Family | Web page | Yes |
| Family group: share the Claude key and the Mac | Settings > Account and family | Settings > Family | Transcribes members' recordings | Web page | Yes, no transcribing |
| Share class schedule, week and day with family; Me / name / Both in the planners; free times | Settings > Account and family, Day, Week | Settings > Family, Day, Week (`Schedules.swift`) | Web window; B: Settings > Account and Family, Week, Day | Web page | Yes |
| Google Calendar links; events in Day, Week, Home and the digest; hiding repeating events | Settings > Assignments and calendar | Settings > Google Calendar; own events kept offline | Web window; B: Settings > Calendars and Import | Web page | Yes |
| Home: greeting, term, classes, to-dos, tests, overdue, this week, heatmap | Dashboard | Home | Web window; B: Today, with the semester bar (no greeting or heatmap) | Web page | Yes |
| Assignment quick view and full page, subtasks, files, links | AssignmentDetail | Quick view sheet, assignment page | Web window; B: pop-up with progress and checklist, page in its own window | Web page | Yes |
| Quick add (typed) and full form, templates, repeats | + button | + button | Web window; B: + button, Shift-Command-A | Web page | Yes |
| Week planner | WeekPlanner | Week | Web window; B: Week, by dragging or with the keyboard | Web page | Yes |
| Day planner, time blocks | DayPlanner | Day | Web window; B: Day, drag to plan, move and stretch | Web page | Yes |
| Class page | ClassDetail | Class page | Web window | Web page | Yes |
| Recordings list, recording page, lecture page | Recordings, RecordingDetail, Lecture | Recordings, recording and lecture pages | Web window; B: Recordings and lecture page, any two panes side by side, or two files | Web page | Yes |
| Fix typos in a transcript, one line or the same words everywhere | Fix typos on the recording page (`TranscriptView`) | Fix typos on the lecture page, or hold a line | Web window; B: Fix Typos, then type in the transcript | Web page | Yes |
| Record a lecture | Record (browser mic) | Record tab, screen off, Live Activity, Action button, Siri | Menu bar recorder, mark and pause hotkeys | Record tab, screen off, notification controls, icon shortcut | Microphone button, Ctrl+Shift+N, minimized |
| Lecture topics: tag, untag, jump to a moment | LectureTopics | Topics card on the lecture page | Web window; B: Topics pane | Web page | Yes |
| Class topics: ranked list, search, sort, rename and merge, tag again | ClassTopics, TagTopicsPanel | Topics section on the class page, under Assignments | Web window | Web page | Yes |
| Concept map: pan, pinch, tap a topic or a lecture dot | ConceptMap | Concept map tab of class Topics (detail beside the map on iPad, below it on iPhone) | Web window | Web page | Yes |
| Obsidian export of a class's topics (zip) | ClassTopics | Obsidian button, then the share sheet | Web window | Web page | Yes |
| Lectures that cover an assignment, Match with Claude | LectureLinks | "From your lectures" card on the assignment page | Web window | Web page | Yes |
| Explain a passage simpler, as an analogy or an example | ExplainSelection (select text on the page) | "Explain it simpler" card on the lecture page: select in a sheet, Explain in the edit menu | Web window; B: select words, press Explain; answers in the Explanations pane | Web page | Yes |
| Whiteboard photos pinned to a recording | Upload on the recording page | Add photos after class (taken-at times) | Web window; B: in the transcript, click one to open it | Web page (upload, no matching by time) | Yes |
| Study plans and study guides | StudyGuide | Study plan sheet, guide page | Web window | Web page | Yes |
| Semester setup, sync, import, wrap up | SemesterSetup, Settings | Settings > Terms | Web window; B: Settings > Semesters, Settings > Calendars and Import | Web page | Yes |
| Appearance: palettes, custom colors, fonts | Settings | Settings > Appearance (synced) | Web window; B: Settings > Appearance, with its own palettes | Web page | Yes |
| Moving background that fades to class colors | `BohoBackground`, `lib/backdrop.js` | Classic: plain paper. Liquid Glass: the same backgrounds as the Mac | Web window; B: soft shapes that follow the class and time of day, film gradients, seasonal ones, blank, or your own photo or video; effects on Today | Web page | Yes |
| Templates | Settings | Settings > Templates | Web window; B: Settings > Templates | Web page | Yes |
| Morning digest | Settings | Settings > Morning digest | Notifications | Settings > Morning digest, This phone | Settings, no notifications on the PC |
| Claude settings | Settings | Settings > Claude | Web window; B: Settings > Claude | Web page | Yes |
| Server health and updates | Settings | Settings > Server health | Updater | Web page | Yes |
| Today at a glance: events, assignments, to-dos | Dashboard, Day | Today widget (`Shared/Today.swift`) | — | — | — |
| Due soon at a glance | Dashboard | Due Soon widget | Menu bar list | — | — |
| App updates | — | Settings > This app, Home banner (SideStore) | Updater | Settings > This app, bar above the tabs | Settings > This app, from your server |
| Obsidian sync of summaries and topics, one way | — | — | ObsidianSync | — | — |
| A class's lectures: each one's recording and notes together, other notes below | Class page, Lectures tab (`ClassLectures`) | Class page, Lectures | Web window | Web page | Yes |
| Notes: per lecture and your own, offline typing, clashes, highlight colors | Notes, Note, class Lectures tab, lecture page (`lib/noteText.js`) | Notes button in the top bar, class page, lecture page, search | Web window; B: Notes page and beside a lecture | Web page | Yes |
| Handwritten pages with Apple Pencil | To read: Notes, class Lectures tab, lecture page, search (`lib/handwriting.js`) | iPad, Liquid Glass: write in Notes, class page, lecture side (`App/B/Hand*.swift`); elsewhere to read (`HandReader`) | B: Notes, class page, lecture side, search, Obsidian, to read | Web page, to read | To read |
| To-dos (private): Home, Week and Day | Todos (`lib/todos.js`) | Todos | Web window | Web page | Yes |
| Notes both ways with an Obsidian vault | Settings card (in the Mac app) | — | VaultSync, VaultEngine | — | — |
| Keyboard shortcuts | Yes | — | Hotkeys | — | Yes |
| Undo after changing a status, checklist included (`done_items`) | Yes (`lib/saving.js`) | — | Web window | Web page | After moving or finishing something |

## Checking a change

1. Web: try it at phone width too (the iPhone app copies the phone layout).
2. iPhone: build, then check light and dark, the largest text size, and offline
   (stop the server: the page should still show what's saved). Check the iPad
   too, in portrait and landscape.
3. Every link to a CourseLoad page must open a native screen on iPhone
   (`InAppLinks` in `ios/App/Native/Shell.swift`).
4. A new server route the iPhone uses needs a test in `backend/tests`.
5. The class guess, lecture numbers and upload steps also exist in Kotlin
   (`Schedule.kt` and `Upload.kt` in `kotlin/core`). Change them together with
   `ios/Shared/Schedule.swift`, `ios/App/PartUpload.swift` and `frontend/src/lib/lectures.js`.
   After changing the upload steps, run `ios/tools/upload-tests/run.sh`.
   The Mac app has its own copy in `mac/Sources/CourseLoad/PartUpload.swift`, tested by
   `mac/tools/upload-tests/run.sh`.
6. Saving assignments, quick add and planning rules exist in Kotlin too (`kotlin/core`, used by
   Android's New style and Windows). Change them with `ios/Core` and run `:core:test`.
7. Saving notes exists three times: `frontend/src/lib/notes.js`, `ios/Core/NoteStore.swift`
   and `mac/Sources/CourseLoad/VaultEngine.swift`. After a change, run `npm test`,
   `ios/tools/note-tests/run.sh` and `mac/tools/vault-tests/run.sh`.
