# Parity checklist: web, Mac and iPhone

When you add or change a feature, find its row and update every app it belongs
in, or note here why one app doesn't have it. "—" means the app doesn't do this
on purpose.

| Feature | Web | iPhone | Mac app |
|---|---|---|---|
| Sign in | Login | Sign-in screen (one-year token) | Its own sign-in |
| Create an account | Register | — (make it on the web) | — |
| Home: greeting, term, classes, tests, overdue, this week, heatmap | Dashboard | Home | Web window |
| Assignment quick view and full page, subtasks, files, links | AssignmentDetail | Quick view sheet, assignment page | Web window |
| Quick add (typed) and full form, templates, repeats | + button | + button | Web window |
| Week planner | WeekPlanner | Week | Web window |
| Day planner, time blocks | DayPlanner | Day | Web window |
| Class page | ClassDetail | Class page | Web window |
| Recordings list, recording page, lecture page | Recordings, RecordingDetail, Lecture | Recordings, recording and lecture pages | Web window |
| Record a lecture | Record (browser mic) | Record tab, screen off, Live Activity, Action button, Siri | Menu bar recorder, mark and pause hotkeys |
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
   (stop the server: the page should still show what's saved).
3. Every link to a CourseLoad page must open a native screen on iPhone
   (`InAppLinks` in `ios/App/Native/Shell.swift`).
4. A new server route the iPhone uses needs a test in `backend/tests`.
