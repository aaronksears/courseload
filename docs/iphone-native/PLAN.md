# Native iPhone app: plan and progress

*Finished in December 2026 and kept as a record. For what the app does now, see [PARITY.md](PARITY.md) and [design-b.md](../design-b.md).*

Goal: replace the iPhone app's "Everything" web view with native SwiftUI screens
that look like the web app's touch layout (`frontend/src/touch/`), talk to the
same API, and keep the recorder, screen-off recording, Live Activity, widgets,
Action button and controls working exactly as they do today.

**Rules for every step**
- One step = one or more small commits on `main`, each one builds (`xcodebuild`
  for the iPhone simulator) and was looked at in the simulator before pushing.
- Update the checklist below in the same commit that finishes a step, with a
  one-line note of anything left over. If work stops partway, the next session
  starts from the first unchecked box.
- The web view stays as a "More > Open the website" fallback until the native
  screens cover everything, so nothing is ever missing on the phone.
- New Swift files go in `ios/App/Native/`, or `ios/Core/` when the Mac app can use them too (synchronized folders, no project edits). Design B's shared colors and backgrounds are in `ios/Glass/`, which the Mac app links as `B/Glassware`.
- Reference for look and behavior: `frontend/src/touch/*.jsx`, `frontend/src/lib/theme.jsx`,
  `frontend/src/index.css`. Screenshots for each step go in `docs/iphone-native/shots/`.
- Every link and button opens a native screen, never the website or the web view:
  links in descriptions, summaries and guides, share links, deep links, search
  results, notification and widget taps. Only links to other sites (a course
  site, the Anthropic Console) open in Safari. Any web fallback left from steps
  3 to 11 is routed to its native screen by step 15 at the latest.
  Done: `InAppLinks` in `Shell.swift` handles every link (the shell's
  `openURL`, summary and guide links, `courseload://` deep links and
  notification taps): /assignments/ID, /classes/ID, /recordings/ID,
  /lectures/CLASS/DATE, /exams/ID/guide, /week, /day, /record, /settings and
  /setup open their screens; any other CourseLoad path opens Home. The
  "website" placeholder screen is gone, and semester setup is native.
  `courseload://web` was removed in step 15.
- Spacing comes from `Space` in `DesignSystem.swift`, never a one-off number:
  `pageInsets()` for page margins (16 sides, 12 under the top bar), `Space.section`
  (24) between titled sections, `Space.card` (16) between stacked cards,
  `Space.heading` (12) from a section title to its content, `Space.eyebrow` (4)
  from an eyebrow to its title, `Space.subtitle` (6) from a title to its details,
  `Space.actions` (16) from a header's details to its buttons. Header cards use
  `Eyebrow` and a 32pt display title, like `PageHeader`.

## Steps

- [x] 0. Plan and progress doc (this file). Done 2026-12-18.
- [x] 1. Design system: palettes (7 presets + your custom ones synced from the
      server), display font (Fraunces bundled, others selectable), paper/surface/
      ink/line/wash/accent/bloom tokens, cards, eyebrow, page header, segmented
      control, status ring, assignment row, round buttons. A debug gallery screen.
      Done: `Shared/Palette.swift` (Theme now follows a light and a dark palette
      choice), `App/Native/DesignSystem.swift`, `Appearance.swift`, gallery at
      courseload://gallery. Body text is the system font (web: Work Sans); title
      fonts offered are Fraunces (bundled, OFL) plus the iPhone's New York,
      Rounded and System. Shots: `shots/01-gallery-*.png`.
- [x] 2. Data layer: full models (assignments with subtasks, files, planned date,
      blocks, terms, templates), one `Store` that loads, caches for offline, and
      saves changes optimistically with rollback.
      Done: `App/Native/Store.swift` + `SchoolData.swift` (models, patches, day
      helpers); ClassInfo/TermInfo in Shared gained the missing fields. Cache is
      `native-cache.json` in the App Group. Checked: load, status change reaches
      the server, offline shows the saved copy, a change made offline is undone.
      Edits made offline are not queued yet (they fail and roll back with a
      message). Demo data: `ios/tools/seed_demo.py`. Shots: `shots/02-data-*.png`.
- [x] 3. App shell: bottom tab bar like the web (Home, Week, big + button, Day,
      Record) with a slim top bar (search, recordings, term filter, settings).
      Record tab is the existing recorder, unchanged.
      Done: `App/Native/Shell.swift` (Router, top bar, semester menu, Liquid
      Glass dock with raised +, toast, offline banner, search sheet). Recordings,
      Settings and the website open as sheets until steps 10 and 12; Week and Day
      show "coming soon" with a link to the website; + is a placeholder until
      step 6; Home is a simple upcoming list until step 4. A recording that starts
      from the Action button or a widget switches to the Record tab. Deep links:
      home, week, day, lectures, web, settings, gallery, record-now.
      Shots: `shots/03-shell-*.png`.
- [x] 4. Home: greeting, current term, class carousel, upcoming tests, overdue,
      this week (due/planned), workload heatmap, all assignments + calendar.
      Done: `App/Native/Home.swift` and `Terms.swift` (term status, the term card,
      and a native term editor: rename with merge, dates, finals, days off, which
      classes are in it). Long-press a row: status, plan for today/tomorrow.
      Tapping a row or class opens a placeholder until steps 5 and 9; "Set up a
      semester" opened the website until step 12; it now opens the native setup. Shots: `shots/04-home-*.png`.
- [x] 5. Assignment: details sheet (quick view), full page, status picker,
      progress, subtasks checklist, files, links, edit form, delete.
      Done: `App/Native/AssignmentScreens.swift` (sheet, page, delete choices
      for a series or a test with sessions, edit form with "also change the
      later ones"), `AssignmentParts.swift` (progress slider or read-only bar,
      checklist with rename/move/delete, Markdown description with a
      formatting bar, files from Photos or Files opened in Quick Look, the
      plan-a-day sheet) and `Markdown.swift`. Search results open the sheet.
      Fixed on the way: renaming a term double-escaped its name in the URL,
      so the server made a new term instead (Store.saveTerm); a filter on a
      term that's gone now falls back to current classes; pushed pages sit
      clear of the dock. Lecture links, the study plan and study guide cards
      come with steps 10 and 11. Shots: `shots/05-*.png`.
- [x] 6. Quick add (+): natural-language add like the web's, and the full form
      with templates and repeats.
      Done: `App/Native/QuickAdd.swift` (one line in, chips for class, date,
      time, type and points, "More details", an Undo toast) and
      `QuickAddParser.swift`, a port of `lib/quickadd.js` and the repeat dates
      of `backend/app/recurrence.py`; `ios/tools/quickadd-tests/run.sh` runs the
      web's 21 parser cases and checks repeat dates against the server's. The
      new-assignment form gained templates, repeats (daily, weekly on chosen
      days, every 2 weeks, monthly, with a count of what it'll make) and "Save
      as template". On a class page quick add will start in that class once
      step 9 sets `Router.classOnScreen`. Shots: `shots/06-*.png`.
- [x] 7. Week planner: days of the week, move sheet, week switcher, swipe actions.
      Done: `App/Native/Week.swift`. Day buttons pinned at the top (dots for
      what's planned), the chosen day's cards below, swipe sideways to change
      day (and week at the ends), prev/Today/next, the week's progress, and
      "Bring in from other weeks". Move a card with its calendar button
      (MoveSheet) or hold it and drag it onto a day. The day strip also stays
      pinned over the other weeks, so those can be dragged in too (the web's
      can't). iPad shows a column per day. Week cards have no long-press menu,
      since holding one picks it up. Rows now offer their status (and on the
      week, "Move to another day") as VoiceOver actions, and page headers keep
      their buttons separate for VoiceOver. "Plan hours" opens the Day tab
      (step 8 reads `Router.day`). Shots: `shots/07-*.png`.
- [x] 8. Day planner: time blocks, add/edit block sheet, drag to reschedule.
      Done: `App/Native/DayPlanner.swift`. Prev/Today/next, hours planned and
      how many of the day's work have time, Timeline / To plan switch (side
      by side on iPad). The timeline has class meetings (striped, skipped
      outside the term and on days off), blocks in side-by-side lanes when
      they overlap, and the current-time line; today opens scrolled to now.
      Tap an open time to add a block, tap a block for the block sheet
      (status, start and length steppers, lengths, Details, Take off), or
      hold and drag it to a new time (15-minute steps). "To plan" lists the
      day's work and what's due soon, each with a button to set aside time
      in the first free spot. The Week's "Plan hours" opens a given day.
      Not yet: the web's mic link on a recorded class meeting (step 10,
      with the native recording page). Shots: `shots/08-*.png`.
- [x] 9. Class page: schedule, assignments, lectures, topics, study, edit class.
      Done: `App/Native/ClassPage.swift`. The header card (number, professor,
      room, days and times, credits, term, notes; Site, Archive, Edit), "+
      Assignment" and "Import file" (CSV or XML into this class), the
      assignments as To do / Done / Calendar (Home's month view), and every
      lecture this term with its recording, status and topics (same rules as
      lib/lectures.js: meeting days between the term's dates, minus days
      off). A class with no term dates offers the term editor. The edit form
      (`ClassFormSheet`) has every field of the web's, including term picker,
      custom color, nicknames, course site and summary instructions, and
      Delete class. Quick add starts in the class whose page is open.
      For now a recorded lecture opens the existing recording screen, and
      "Upload" for a missed lecture is left to step 10, which builds the
      native recording and lecture pages. Topics and study live on the
      lecture and study screens (steps 10 and 11). Import file was checked
      only as far as the server route; picking a file from Files wasn't run
      in the simulator. Shots: `shots/09-*.png`.
- [x] 10. Lectures and recordings: list, recording page (player, marks, photos,
      transcript, summary), lecture page; joined up with the recorder.
      Part 1 done: the native recording page (`Native/RecordingPage.swift`,
      `Native/RecordingClaude.swift`) replaces the old one from the class page.
      It has the header with edit, share (audio, transcript, subtitles, summary),
      delete and each part's status with retry or delete; a player that plays
      the parts as one timeline with the sign-in header (±15 s, 1x to 2x, a
      scrubber with part breaks, photo ticks and marks, and a mark button);
      important moments; photos with a viewer (swipe, caption, play from here,
      share, delete); the Claude summary (cost estimate, model choice,
      instructions, re-summarize, edit the text, queued and failed states,
      [12:34] links that seek); topics; and the transcript grouped by speaker
      (tap to play, rename a speaker, copy, mark, the playing line highlighted
      and followed). Checked on a local server with a spoken test clip:
      playback over Range requests, seeking from a summary link, a photo and a
      transcript line, adding and removing a mark, editing the type, a caption
      and a speaker's name. Summarize and tag were not run (no API key locally).
      Part 2 (`Native/RecordingsList.swift`): the top bar's Recordings sheet
      (class filter, title filter, status, summary star; it follows the semester
      picker and refreshes while anything is busy), a page for a lecture with no
      recording (Record, which opens the Record tab on that class and title, and
      Upload audio; it switches to the recording once there is one), and uploading
      from Files (guesses the class and day from when the file was saved, can add
      to a recording from the same day, resumes after a failed piece). "Add audio
      from Files" and the share items sit in the recording page's ••• menu. The
      recorder's saved card gets an "Open the recording" button; recording itself
      is unchanged. Checked: an upload from Files (guessed Creative Writing, Dec 4,
      "Lecture 1"), its parts and chunks on the server, the new page opening, the
      lecture page and the Record handoff, sharing the audio. Not checked here:
      the saved card's new button (needs a real recording) and a multi-piece
      upload over 8 MB. Sharing takes a few seconds with no spinner yet (step 15).
      The old LecturesView and LectureDetailView are no longer reachable and go
      in step 15. Shots: `shots/10-*.png`.
- [x] 11. Study: upcoming tests, study plan, study guides (view and share).
      Done: `App/Native/Study.swift`. Exam and quiz pages get the study plan
      card (countdown, sessions with status rings, missed-session warning with
      Reschedule, Redo plan, Re-spread) and the plan sheet with a live preview
      of the dates (Sunday skipped unless the week shows it). The study guide
      card opens the guide page: pick lectures and materials, summaries or
      transcripts, instructions, model menu with cost, write or rewrite; then
      read it with [L3 12:34] citations that open the lecture paused at that
      moment, edit the text, share the .md, and make, copy, share or turn off
      read-only links. Class pages get a Study section (each exam's guide and
      the class materials: add files, paste text, change kind, open, remove).
      Upcoming tests on Home were already native (step 3). Checked on the
      local server: pasted a material, saved picks, a guide put in the
      database by hand (no API key locally, so Claude itself wasn't called),
      citation seek, a week-long share link that opens signed out, a 4-session
      plan, ticking a session moves the exam to 25%, a backdated session
      rescheduled to today. Not checked: adding files (same importer as the
      upload sheet), a real Claude build. Shots: `shots/11-*.png`.
- [x] 12. Settings: appearance, account, terms, notifications, server, recorder
      options; semester setup.
      Done: `App/Native/Settings.swift` (one list of pages: terms, morning
      digest, templates with starter ideas, appearance, recording and storage,
      Claude key/model/instructions/usage/top-ups, account and password, server
      health, this app) and `App/Native/SemesterSetup.swift` (the four-step new
      semester sheet from Settings, Home and quick add; Canvas and Learning
      Suite feeds with per-course switches and class pickers; spreadsheet import
      and template; per-term zip download and photo delete). The morning digest
      reaches this iPhone as local notifications: new `GET /api/digest/upcoming`
      (test in `backend/tests/test_digest_health_semester.py`) gives the next
      week's digests, which the app schedules at the digest time on each
      refresh. Tapping one opens the Day tab. Downloads stream to a file and
      open the share sheet. Left over: the web Settings' layout card is not
      needed on the phone. Shots: `shots/12-*.png`.
- [x] 13. Widgets and Live Activity use the chosen palette; deep links open the
      new screens.
      Done: the Due Soon and Start recording widgets reload the palette on
      every timeline (the app already reloads them when you change it). Each
      item in a medium or large Due Soon widget opens that assignment's page
      (`courseload://assignments/ID`); the small one opens Home. The Live
      Activity uses your dark palette (paper behind, ink text, accent Mark
      button); recording stays red. Every `courseload://` link goes through
      `InAppLinks`. Not checked live: the simulator's microphone was waiting
      on a macOS permission pop-up, so a recording (and its Live Activity)
      could not run; check it on the phone.
- [x] 14. Updates: version check against the server and a SideStore source the
      server publishes, so new builds install with one tap.
      Done: `backend/app/routers/iosapp.py` (owner-only `POST /api/ios/build`,
      signed-in `GET /api/ios/latest`, public `/ios/source.json` and
      `/ios/CourseLoad.ipa`; tests in `backend/tests/test_ios_updates.py`),
      `bash ios/build-ipa.sh --publish`, and `App/Native/AppUpdates.swift`
      (a "Build N is ready" card on Home that you can dismiss per build, and an
      Updates card in Settings > This app with Install, Check now and Add
      source). Install opens `sidestore://install?url=…`; with no SideStore the
      app says so. Shots: `shots/14-*.png`.
- [x] 15. Polish pass: haptics, pull to refresh, offline banner, dark mode,
      larger text sizes, empty states, iPad layout; remove the web tab.
      Done: the web view is gone (WebAppView, WebsiteSheet, `courseload://web`)
      along with the old Lectures, Settings and Due Soon screens; sign-out
      still clears anything an older version's web view saved. Pull to refresh
      now also on Week, Day and assignment pages. At the largest text sizes the
      top bar, dock, pill switches, date switcher and timeline hours stop
      growing at xxxLarge so their words stay whole (`Space.controlTextCap`);
      page text keeps growing. Offline banner checked with the server stopped.
      iPad: the app targets iPad and Week/Day use wide layouts, but I couldn't
      open the iPad simulator this run (it needs your OK in the simulator panel),
      so iPad is untested. Shots: `shots/15-*.png`.
- [x] 16. Docs: `docs/iphone.md` updated, and a parity checklist so web, Mac and
      iPhone stay aligned.
      Done: the guide describes the native app, updates from your server and
      the widgets' links; `PARITY.md` lists each feature across the three apps
      and what to check when one changes.

## Notes
