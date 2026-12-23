# Parity checklist: web, Mac and iPhone

When you add or change a feature, find its row and update every app it belongs
in, or note here why one app doesn't have it. "—" means the app doesn't do this
on purpose.

The iPhone column covers the iPad too: the same app, with wider layouts where
there's room (Week in two columns, Day beside its timeline, the concept map
beside the topic's detail, big sheets page-sized).

| Feature | Web | iPhone | Mac app |
|---|---|---|---|
| Sign in | Login | Sign-in screen (one-year token) | Its own sign-in |
| Create or request an account | Register | — (ask on the web) | — |
| Approve or decline account requests (owner) | Settings > Account and app, dot on the Settings button | Settings > Family and account requests | Web window |
| Family group: share the Claude key and the Mac | Settings > Account and app | Settings > Family | Transcribes members' recordings |
| Home: greeting, term, classes, tests, overdue, this week, heatmap | Dashboard | Home | Web window |
| Assignment quick view and full page, subtasks, files, links | AssignmentDetail | Quick view sheet, assignment page | Web window |
| Quick add (typed) and full form, templates, repeats | + button | + button | Web window |
| Week planner | WeekPlanner | Week | Web window |
| Day planner, time blocks | DayPlanner | Day | Web window |
| Class page | ClassDetail | Class page | Web window |
| Recordings list, recording page, lecture page | Recordings, RecordingDetail, Lecture | Recordings, recording and lecture pages | Web window |
| Record a lecture | Record (browser mic) | Record tab, screen off, Live Activity, Action button, Siri | Menu bar recorder, mark and pause hotkeys |
| Lecture topics: tag, untag, jump to a moment | LectureTopics | Topics card on the lecture page | Web window |
| Class topics: ranked list, search, sort, rename and merge, tag again | ClassTopics, TagTopicsPanel | Topics section on the class page, under Assignments | Web window |
| Concept map: pan, pinch, tap a topic or a lecture dot | ConceptMap | Concept map tab of class Topics (detail beside the map on iPad, below it on iPhone) | Web window |
| Obsidian export of a class's topics (zip) | ClassTopics | Obsidian button, then the share sheet | Web window |
| Lectures that cover an assignment, Match with Claude | LectureLinks | "From your lectures" card on the assignment page | Web window |
| Explain a passage simpler, as an analogy or an example | ExplainSelection (select text on the page) | "Explain it simpler" card on the lecture page: select in a sheet, Explain in the edit menu | Web window |
| Whiteboard photos pinned to a recording | Upload on the recording page | Add photos after class (taken-at times) | — |
| Study plans and study guides | StudyGuide | Study plan sheet, guide page | Web window |
| Semester setup, sync, import, wrap up | SemesterSetup, Settings | Settings > Terms | Web window |
| Appearance: palettes, custom colors, fonts | Settings | Settings > Appearance (synced) | Web window |
| Templates | Settings | Settings > Templates | Web window |
| Morning digest | Settings | Settings > Morning digest | Notifications |
| Claude settings | Settings | Settings > Claude | Web window |
| Server health and updates | Settings | Settings > Server health | Updater |
| Due soon at a glance | Dashboard | Due Soon widget | Menu bar list |
| App updates | — | Settings > This app, Home banner (SideStore) | Updater |
| Obsidian notes sync | — | — | ObsidianSync |
| Keyboard shortcuts | Yes | — | Hotkeys |

## Checking a change

1. Web: try it at phone width too (the iPhone app copies the phone layout).
2. iPhone: build, then check light and dark, the largest text size, and offline
   (stop the server: the page should still show what's saved). Check the iPad
   too, in portrait and landscape.
3. Every link to a CourseLoad page must open a native screen on iPhone
   (`InAppLinks` in `ios/App/Native/Shell.swift`).
4. A new server route the iPhone uses needs a test in `backend/tests`.
