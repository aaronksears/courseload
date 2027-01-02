# Design B: what's native, and what's left

In the app, design A is called **Classic** and design B is called **Liquid Glass**.

It's on the Mac, iPhone and iPad, never the website. Android has its layout without the glass, called **New**
([below](#android)). The first table is the Mac: every
feature of design A, and where it is in design B. iPhone and iPad follow. [PARITY.md](iphone-native/PARITY.md) covers the other apps.

| Area | Feature | Design B |
|---|---|---|
| Today | Today, overdue, next days, tests, to-dos, schedule | Done |
| Today | Semester progress bar (`ios/Glass/SemesterBar.swift`, shared by Mac, iPhone and iPad) | Done |
| Today | Workload chart, full assignment list with sorting, month calendar, classes with progress | Done, on the Assignments page and each class's Overview |
| Assignments | Status, progress, checklist, files, course link, pop-up, side view, window, series and study session deletes | Done |
| Assignments | Quick add | Done |
| Assignments | Full form for a new one: repeats, templates, description, day to do it by | Done, under More Options |
| Assignments | From your lectures: see and open the moments | Done |
| Assignments | From your lectures: Match with Claude, with its price; add or remove a topic | Done |
| Assignments | Study plans: make, replace, spread out again | Done |
| Week | Drag, keyboard, unplanned, events, to-dos, hide Sunday | Done |
| Week, Day | Family schedules: Me, someone else, both | Done. Dragging is off while someone else's schedule shows |
| Day | Time blocks, needs a time, events, to-dos | Done |
| Day | Open a class's lecture from its time | Done |
| Recordings | List, missed lectures, search, class filter, group by week or class, collapse, delete | Done |
| Recordings | Upload an audio or video file; add a part to a recording | Done |
| Recordings | Record, pause, mark, add to an earlier recording, choose the microphone | Done |
| Lecture | Play, speed, skip, marks, photos with captions, rename speakers, edit details, export, transcribe again, delete a part | Done |
| Lecture | Fix typos in place, fix the same word everywhere, put back the original | Done |
| Lecture | Summary: model, speed, price, instructions, topics too, edit, low credit warning | Done |
| Lecture | Topics: find, find again, model and price, jump to a moment, remove one | Done |
| Lecture | Explain selected words: three ways, model and price, saved answers | Done |
| Lecture | A page for a lecture that hasn't been recorded | Done |
| Lecture | Files: add, drop on the page, open, rename, take off, delete. They're the class's files too | Done, on iPhone too |
| Lecture | A file on either side of the page: this lecture's by default, or any from the class and its assignments | Done, on iPad too |
| Files | Open inside the app: PDFs with pages, zoom and find, text, and the rest through Quick Look. Another app or a saved copy from the same page | Done, on iPhone too (Quick Look) |
| Class | Syllabus with its own button; an icon and icon color for each class | Done, on iPhone too. The website can also mark a file as the syllabus |
| Notes | Write, format, highlight, code and code blocks, formulas (drawn, with a preview while typing), find, collapse, delete and restore, clashes, Obsidian changes | Done |
| Class pages | Overview, assignments, lectures, topics, concept map, study tab, add or edit a class | Done |
| Class pages | Concept map ([force-graph](https://github.com/vasturiano/force-graph), in a web view of its own so it can't hold up the app): drag topics (the rest follow), drag the map or use two fingers to move, pinch or mouse wheel to zoom, double-click to fit | Done |
| To-dos | Add with a day, rename, reorder, move to another day, finished ones, undo a delete; today's in the menu bar panel | Done |
| Class pages | Rename and merge topics, find topics for a whole class, Obsidian zip | Done |
| Study | Study guides: pick what goes in, model and price, read, edit, share, print, save | Done |
| Search | Topics, transcripts and notes from Command-K | Done |
| Mac extras | Menu bar panel, Spotlight | Done |
| Settings | Terms, wrap up, semester setup, school sync, spreadsheet import, export | Done |
| Settings | Calendars, digest, templates, shortcuts, sharing and family, password | Done |
| Settings | Claude: key, usual model and speed, usual and per-class instructions, usage, credit | Done |
| Settings | Obsidian, recording storage, server health, updates | Done |
| Settings | B's palettes, custom colors, softer color picker, light or dark, twenty-six backgrounds, including ten for holidays and seasons, blank, and your own photo or video; seven effects on the home page, with sliders for opacity, color, softness, grain and speed | Done. Palettes you make are shared with your other Apple devices, apart from design A's |
| Account | Sign in, ask for an account, change server | Done |

## App icon

Classic keeps the original icon and Liquid Glass has its own: the same three books in glass. It follows the style, not the
palette, and has a dark version. On the Mac that goes with the app's Light or dark choice, or the Mac's dark mode on Match Mac. The icon is `ios/App/GlassIcon.icon`, for Icon Composer. After changing it, run
`bash mac/Resources/icon.sh` (needs Xcode) for the Mac's pictures.

- **iPhone and iPad:** `Style.matchIcon`, whenever the app opens or the style changes. iOS shows its own message each time the icon changes. Light or dark is up to the Home Screen (Edit > Customize); on Default, every icon stays light in dark mode.
- **Mac, open:** `B/DockIcon.swift` sets the Dock icon.
- **Mac, closed:** the Dock runs `mac/DockTile`, a plug-in inside the app, if CourseLoad is kept in the Dock.
- Finder and notifications on the Mac keep the original. Changing the installed app's icon would break its signature.

## Rules

- Nothing goes to Claude until its price and model have been on screen and its button was pressed.
- Spotlight gets titles, class names and dates only. It's emptied on sign-out and when you switch to design A.
- A palette's colors are nudged where they'd make words hard to read: 4.5 to 1 or better, light and dark (`mac/tools/ink-tests`).
- Something hidden still counts: a hidden Sunday says how much is on it.
- Not started is always 0%, and nothing reopened stays at 100%: with a finished checklist, In progress gives its last step back. The server (`progress.py`), website (`saving.js`) and apps (`WeekPlan.applied`) follow the same rule. Changes to one assignment are saved in order, and only the last answer is shown.

## iPhone

Turned on in **Settings > Appearance > Style**, on iOS 26 or later. Classic stays the default. Screens are in `ios/App/B`. Pages both styles share take their colors, cards and buttons from `DesignSystem.swift` and `PaletteStore`, which switch with the style; widgets follow the same colors.

| Page | State |
|---|---|
| Tab bar (Today, Week, Add, Lectures, Notes), record strip, semester menu, messages | New layout |
| Today, with classes, schedule, tests and to-dos | New layout |
| Week: one day at a time as a list or a timeline, "Other assignments" lists all unfinished work not planned for that day (folds away). Drag onto a day, into the list, or onto an hour; the days come back at the top while dragging. The drag is the app's own (`Lift`, `CarriedCard` in `Carrying.swift`), not iOS's, so there's no plus badge and the card keeps its size. Holding a row lifts it here instead of opening its menu | New layout |
| Assignments, lectures list, colors and background | New layout, also in Settings > Appearance. Palettes can be made, edited, copied and deleted, with the gentle color picker |
| Recording, one lecture (transcript, summary, notes, files), the player over the tab bar | New layout |
| Files kept with a lecture: add, open in the app, rename, take off, delete | New on iPhone |
| Class page: Overview, Work, Lectures, Topics, Study, class details | New layout |
| Syllabus: add, replace, open in the app | New on iPhone |
| Class icon and its own color, in the class form | New on iPhone |
| Notes: list by class (classes fold), find, semester, new, recently deleted | New layout |
| Code, code blocks and formulas in notes, while writing and reading | New on iPhone |
| Widgets: Today, Due Soon, Start Recording (`ios/Widgets/GlassWidgets.swift`), in the chosen background and class icons. One surface with an even margin, rows the same height and evenly apart | New look; Classic's are unchanged |
| Live Activity in the new colors | Built, not yet seen on a phone |
| Assignment page and pop-up | New layout (`GlassWorkPage.swift`) |
| Search: classes, assignments, topics, notes, words said in lectures (`/search`; saved things only when offline) | New layout (`GlassSearch.swift`) |
| Family schedules in Week: Me, a person, or everyone, for the day you pick | New layout |
| Quick add, assignment form, study guides and plans, topics and concept map, semester setup, settings | Dressed: Classic's layout in the new colors, cards and glass buttons |
| Text size | Grows up to the first accessibility size; past that, rows stop fitting |

### iPad

Built from the same pieces as the iPhone, laid out like the Mac (`PadShell.swift`, `PadWeek.swift`, `PadLecture.swift`).
`GlassHome` picks the layout: a window wide enough for a sidebar gets `PadShell`, a narrow one gets the iPhone's tabs.
Pages read `\.pad` from the environment to use two columns.

| Part | On iPad |
|---|---|
| Sidebar | Today, Week, Day, Assignments, Lectures, Notes, classes that open to their parts, the class meeting now, semester, settings. Hidden upright, back when turned sideways |
| Week | A column for each day, drag between them, "From other weeks" along the bottom |
| Day | Hours beside what needs a time; drag onto the hours, or tap the calendar button |
| Lecture | Two sides, each showing any of transcript, notes, summary, topics, explanations or files; drag the bar between them |
| Notes | The list beside the open note |
| Today, class overview, assignment, making a study guide | Two columns |
| Keyboard | Command-1 to 6 for pages, N add, K search, P play, Shift-Command-R record. Command-comma belongs to iPadOS; adding it again crashes the app |
| Handwritten pages | In Notes, class pages and lectures, see below |
| Not built | More than one window |

## Android

Turned on in **Settings > This app**. Classic stays the default. Screens are in
`android/app/.../frost`, on `kotlin/core` and `kotlin/look`. The layout follows `ios/App/B`; the surfaces are
**Frost**: softly tinted, slightly see-through, with a light edge and a shadow, and no live blur.

| Page | State |
|---|---|
| Tab bar, record strip, semester menu, messages with Undo | Native |
| Today, Assignments, month, workload | Native |
| Week as a list or timeline: drag to a day or an hour, move and stretch blocks | Native |
| Assignment pop-up and page, move, to-dos, quick add, full form | Native |
| Record | Native |
| Colors and background: every background, your own photo or video, palettes you make | Native. The drawn ones need Android 13; older phones get Soft Shapes, Still, Blank and Your Own |
| Effects on the home page | Native |
| Saved days readable offline | Native |
| Celebrations | Native |
| Lectures: list, player that keeps going with the screen off, transcript and fixes, summary, topics, photos, files, adding audio | Native |
| Notes: formatting, formulas, offline typing, both copies kept after a clash, recently deleted | Native |
| Handwritten pages | Native, to read |
| Class pages: Overview, Work, Lectures, syllabus, import, archive | Native |
| A class's Topics, concept map and Study, and adding class files | Native |
| Study plans and guides, explanations, search, family schedules | Native |
| Adding and editing a class, semester setup, imports, all of Settings | Native |
| The recorder's dark screen | Native |

`FilmSource.kt` is `ios/Glass/film.metal` in Android's shader language: change both together. `Effect.kt` follows
`Effect.swift`, and `EffectTest.kt` runs the cases in `mac/tools/effect-tests`.

## Windows

Only the new design. Screens are in `windows/`, laid out like `mac/Sources/CourseLoad/B`, on the same Frost surfaces and
shared Kotlin as Android. [windows.md](windows.md) has installing, building and the files.

| Page | State |
|---|---|
| Sidebar, toolbar, back and forward, search, shortcuts, right-click menus | Native |
| Today, Week, Day, Assignments as a list or month: drag to plan, move and stretch | Native |
| Assignment pop-up, side view and page, quick add, full form, to-dos | Native |
| Recordings, and the two-sided lecture page: transcript, notes, summary, topics, explanations, files | Native |
| Notes: formatting, formulas, offline typing, both copies kept after a clash | Native |
| Class pages, study guides and plans, semester setup, imports, family, Settings | Native |
| Backgrounds, effects, palettes, celebrations | Native |
| Recording, updates | Native |
| Handwritten pages | Native, to read |
| Transcription, Obsidian, reminders, tray icon, more than one window, undo for everything | Not built |

## Handwritten pages

On iPad (26 or later), New note in Notes and on a class page offers Typed or Handwritten. A lecture can have both: Handwriting is
one of the choices for its two sides, and in Notes it stays one row, with a Typed/Handwritten switch above the page. A page is one long sheet that
grows down and to the right, on grid, plain, lined or dotted paper, with Apple's own pens (PaperKit). The Pencil writes and
fingers move the page. Nothing is kept until the first mark.

| Part | Where |
|---|---|
| Server | `backend/app/drawings.py`, `routers/drawings.py`, table `drawings`; the files are in `data/ink` |
| Saving, offline, clashes, trash | `ios/Core/HandStore.swift`, tested by `ios/tools/hand-tests/run.sh` |
| The page, its PDF, reading it | `ios/App/B/HandCanvas.swift`, `HandInk.swift`, `HandPane.swift` (`HandBoard` is the page alone, `HandSide` a lecture's) |
| A lecture on a wide iPad | `PadLecture` in `ios/App/B/PadLecture.swift` |
| iPhone and Classic, to read only | `HandReader` in `ios/App/Native/Notes.swift` |
| Mac, to read only | `mac/Sources/CourseLoad/B/Study/HandPane.swift` |
| Website and Android, to read only | `frontend/src/pages/Handwriting.jsx`, `components/HandSheet.jsx` (pdf.js, loaded when needed) |
| Obsidian, one way | `VaultEngine.writePages`, a note with the words in each class's `CourseLoad/Handwriting` (a semester's for General), its PDF in `PDFs` inside that |

- Every stroke is saved on the iPad, and a few seconds after a pause the drawing and a PDF of it go to the server. Everything
  but the iPad shows the PDF.
- About 12 seconds after that the iPad reads the handwriting and sends the words, for search. Claude never gets the drawing or the words.
- Changed on two devices: both are kept, and writing carries on in the copy without a break.
- Apple's pens can't be moved off the bottom of the screen, so a lecture's player sits beside its name while they're out (`PlayerSpot`).
- A page with no typed note beside it is listed by itself (`HandStore.loose`, `loosePages` on the website: keep them the same).
- Only what version 26 can open goes on a page (`HandInk.features`).
- Simulator tests write with a finger: launch with `-hand.finger YES` and bring the pens out first.

## Effects on the home page

Snow, fireworks, hearts, clovers, petals, bats and leaves, over any background. None is the usual one. They run only on Today.

- `Effect.swift` (`Flurry`) keeps track of everything and moves it, with no views in it. `EffectDraw.swift` draws it, `EffectStage.swift` has the page's clock and where its cards are, `EffectInput.swift` (Mac) and `PhoneEffect.swift` take the pointer and fingers.
- Snow comes from the sky. A card in the open gets a deep drift; one right under another gets a dusting, a little deeper at the ends, and snow never fills more than about 60% of the gap.
- Snow moves with its card when the page scrolls. On a touch screen only a sideways drag from the snow picks it up; anything else scrolls.
- The clock stops with Reduce Motion, in Low Power Mode, on other pages and when the window isn't in front. What's in the air fades out first.
- Snow takes about a fifth of one processor core on a Mac while it falls, most of it SwiftUI laying out the window for each picture.
- Checks: `bash mac/tools/effect-tests/run.sh`.

## Backgrounds on iPhone and iPad

Every page there has its own background. A page that opens takes over the last one's colors and shapes (`InkLayer.take`),
then fades to its own, so it looks like the Mac's single background.

## Files beside a lecture

Either side of a lecture can show a file, or both can, each with its own dropdown (`ios/Core/Shelf.swift`: one shelf per
side, which moves with it when the sides trade places). On iPad, text files use our own reading view, because Apple's preview
brings up a hidden keyboard that shrinks the page.

## Celebrations

Finishing an exam, a project or anything worth 50 points splashes ink from its circle. Finishing the last thing in a week
of three or more sends up a wave for each class, up to four, which sinks away. Only the week has a note: a large progress circle fills with a layer for each class, then its checkmark lands over one line of text. The rules match the
website's (`ios/Core/Finish.swift`, tested in `mac/tools/week-tests`); the drawing is `ios/Glass/Celebrate.swift`. On
iPhone and iPad it draws in its own window (`CheerWindow.swift`) so it shows over open sheets, and touches pass through. With Reduce
Motion only that note shows. It starts with the change on screen, without waiting for the server, and stops if the change
couldn't be saved. The switch is **Celebrations**, kept on each device.
