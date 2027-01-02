# Usage guide

[Back to the README](../README.md)

- [Classes and semesters](#classes-and-semesters)
- [Assignments](#assignments)
- [Sync Canvas and Learning Suite](#sync-canvas-and-learning-suite)
- [Import a spreadsheet](#import-a-spreadsheet)
- [Plan your week](#plan-your-week)
- [Plan your day](#plan-your-day)
- [To-do list](#to-do-list)
- [Google Calendar](#google-calendar)
- [Share schedules with family](#share-schedules-with-family)
- [Recurring assignments](#recurring-assignments)
- [Templates](#templates)
- [Start a new semester](#start-a-new-semester)
- [Workload heatmap](#workload-heatmap)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Install on your phone](#install-on-your-phone)
- [Record lectures](#record-lectures)
- [Notes and Obsidian](#notes-and-obsidian)
- [Change the look](#change-the-look)

## Classes and semesters

Add classes from the dashboard. The semester menu at the top switches between your
current classes, a single semester, archived classes and everything.

When a semester ends, open a class and click **Archive**, or pick the semester in the
menu and click the archive button beside it. Archived classes are hidden from the
dashboard and planner, but nothing is deleted. Click **Unarchive** on a class to bring
it back.

## Assignments

Add assignments one at a time from a class's page, or use a sync or an import. Click an
assignment on the dashboard, calendar or planner for a quick view, where you can:

- Change its status or drag the progress slider.
- Write a description with headings, lists and links.
- Attach files up to 25 MB each.

## Sync Canvas and Learning Suite

Go to **Settings**, find **Canvas and Learning Suite**, and click **Connect a feed**.

| Source | Where to get it | What it covers |
| --- | --- | --- |
| Canvas calendar feed | Canvas > **Calendar** > **Calendar Feed** | All your Canvas courses |
| Learning Suite course feed | Open a course > **Schedule** > **Get iCalendar Feed** | One course, so add one per course |
| Canvas access token (optional) | Canvas > **Account** > **Settings** > **New Access Token** | Adds points and marks submitted work as done; your school may not allow it |

The app checks for changes every 4 hours, or when you click **Sync now**. Your progress
and the days you've planned are kept.

Expand a source to see its courses. There you can untick a course to stop syncing it,
choose which class its assignments go into, and decide whether courses that appear later
are included.

Feed links and tokens are private. They're stored in the app's database, so treat copies
of your `data` folder as private too.

## Import a spreadsheet

1. In **Settings**, download the CSV template.
2. Fill it in with Excel, Google Sheets or Numbers, and save it as CSV.
3. Upload it in **Settings**.

| Column | Required | Notes |
| --- | --- | --- |
| `class` | Yes | Classes that don't exist yet are created |
| `title` | Yes | |
| `due_date` | Yes | For example `2027-01-12` or `1/12/2027` |
| `type` | No | `homework`, `reading`, `quiz`, `exam`, `project` or `other` |
| `due_time` | No | For example `11:59 PM` or `23:59` |
| `preferred_date` | No | The day you want to work on it |
| `points` | No | |
| `description` | No | |

Assignments you already have are skipped, so you can add rows and upload the same file
again.

You can also import a file from a class's page, and every row goes into that class. That
page accepts XML too; see [sample_assignments.xml](../sample_assignments.xml) for the
format.

## Plan your week

Drag an assignment onto the day you want to do it. **Bring in from other weeks** lists
work from outside the week you're viewing. The planner shows Monday to Saturday, and you
can add Sunday in **Settings**.

## Plan your day

The **Daily planner** tab shows one day as a timeline. **For this day** lists what you
dragged onto that day in the weekly planner, and **Due soon** adds work due in the next
three days. Drag one onto the timeline to set aside time for it. Drag a block to move it,
drag its bottom edge to change its length, or drag it back to the list to remove it.
Click an empty spot to add a block that isn't an assignment, like a work shift. Your
class meeting times show as striped blocks. Click a date in the weekly planner to open
that day.

## To-do list

For things outside school. Add one in **To-do** on the Dashboard (Home on a phone), with a day if
you like. Ones with a day also show in your Week and Day, where **+ To-do** adds one to that day.
Click the circle to mark it in progress, then done. Click the title to change or delete it.
In the week, drag one to another day (on a phone or tablet, hold it first). Unfinished ones with
no day, or from another week, wait under **Bring in from other weeks**.

In the Mac app's Liquid Glass style, click a to-do's words to rename it, click its day to pick another, and drag
it to change the order (dropping it on a to-do with a different day moves it to that day). Finished ones
are folded at the bottom of the list on Today, and deleting one offers Undo. The order is the same on
every device.

To-dos are private, even if you share your schedule, and don't count toward class progress.

## Google Calendar

Events from a Google calendar show in the daily and weekly planners, on the dashboard
and in the morning digest, apart from your homework. CourseLoad only reads the calendar.

1. On a computer, open [Google Calendar](https://calendar.google.com).
2. Point at the calendar's name on the left, click the three dots, then **Settings and
   sharing**.
3. Under **Integrate calendar**, copy **Secret address in iCal format**.
4. In CourseLoad, go to **Settings > Assignments and calendar > Google Calendar** (on a phone,
   **Settings > Google Calendar**), click **Add a calendar** and paste it.

Anyone with that address can read the calendar, so keep it private. CourseLoad never
shows it again after you add it. Some school and work accounts don't offer it.

CourseLoad checks for changes every 30 minutes, but Google can take a few hours to pass
them on. The refresh button checks right away.

To leave out a repeating event, such as a class CourseLoad already has, open **Repeating
events** under the calendar and uncheck it. Ones at the same time as a class are listed
first. It disappears from the planners, the dashboard, the digest and what family sees, and
your Google Calendar isn't changed.
If the same event is in more than one of your calendars, hiding it once hides it in all of
them, and in a family member's schedule when you look at it.
Single events with the same name and times are hidden along with it, since Google sometimes
keeps one date as a separate copy.

## Share schedules with family

People in the same family group can see each other's schedules. Nothing is shared until
you turn it on in **Settings**, under **Family**, and leaving the family turns it off.

| Switch | What they see |
| --- | --- |
| Class schedule | Your classes with their days, times and rooms |
| Week | Classes, calendar events, and the names of work planned or due each day |
| Day | Classes, calendar events, planned times and that day's work |

A choice then appears above the planners: **Me**, the other person's name, or **Both**.
Both puts the days side by side and marks the times you're both free, between 8 AM and
10 PM. That needs the other person to share their day. Nobody can change anyone else's
schedule, and notes, points, files and recordings are never shared.

To keep a calendar to yourself, turn off its **Family can see it** switch. You may then
look free during its events. Events marked private in Google show only as "Busy".

## Recurring assignments

In the new-assignment form, set **Repeats** to daily, weekly (pick the days), every two
weeks or monthly, and choose an end date. Each one is its own assignment. Put `{n}` in
the title to number them, like `Reading quiz {n}`. When you edit one, tick **Also change
the later ones** to copy the change forward. Deleting one asks whether to delete just
that one, it and the later ones, or the whole series.

## Templates

**Settings > Assignments and calendar > Assignment templates** saves setups you reuse, like a lab report with its
usual steps, type, due time and how many days early you want to finish. Pick a template
at the top of the new-assignment form to fill it in, or click **Save as template** in the
form.

## Start a new semester

**Settings > Semesters > Start a new semester** walks you through archiving last term, adding each
class with its meeting times, color and course site, connecting Canvas and Learning Suite
feeds, and picking a palette.

## Morning digest

Each morning CourseLoad sends one notification with what you planned for today, what's
due in the next couple of days, today's classes and your next test. Set the time in
**Settings > General > Morning digest**.

- **iPhone or iPad:** add CourseLoad to your Home Screen, open it from there, go to
  Settings and tap **Get it on this device**. This needs iOS 16.4 or later; Safari tabs
  can't get notifications.
- **Mac app:** it shows the digest itself. Turn it off for the Mac in the same card.
- **Android app:** tick **This phone** in the same card. The app sends the notification itself.
- **Other browsers:** Chrome, Edge and Firefox can get it too with **Get it on this device**.

Notifications go through Apple's, Google's or Mozilla's free push services, so the
server needs your HTTPS web address (the Cloudflare Tunnel) for phones to sign up.

## Wrap up a semester

**Settings > Semesters > Wrap up a semester** downloads a term as one zip with a
folder for each class: a spreadsheet of assignments, attached files, and each lecture's
summary, transcript, audio and photos. **Delete photos** then removes that term's lecture
photos and images attached to assignments. Delete the term's audio under
**Settings > Recordings and notes > Recording storage**.

## Workload heatmap

The dashboard's **Semester workload** shades each day by how much is due. Exams and
projects count three times as much as homework. The bars on top total each week, and the
heaviest weeks ahead are marked. Click a day or week to open it in the weekly planner.

## Keyboard shortcuts

Press `?` anywhere to see them. The defaults: `G` then `D`, `W`, `T` or `S` to go to the
dashboard, weekly planner, daily planner or settings; `N` new assignment; `C` new class;
`Q` quick add; `[` and `]` previous and next week or day; `T` today; `J` and `K` next and
previous assignment, `Enter` to open it and `X` to change its status. Change any of them, or
turn them off, in **Settings > General > Keyboard shortcuts**.

## Install on your phone

The [iPhone and iPad app](iphone.md) is native, records lectures and has widgets. To use the
website instead, open CourseLoad in Safari, tap **Share**, then **Add to Home Screen**. On
Android, get [the Android app](android.md), which can also record lectures, or use Chrome's
menu and **Install app**. **Settings > General > Install on your phone** has
an Install button where the browser supports it. The installed app keeps the last
assignments you loaded, so you can read them with no connection. Changes need a
connection.

## On a phone or tablet

Phones and tablets get a layout made for touch, with its own screens. The desktop
layout doesn't change.

- **Settings:** a short menu, where each row opens its own page: Semesters, Assignments,
  Google Calendar, Recordings, Claude, Appearance, Morning digest, Install on your phone, Family, Password
  and, for the owner, Server.
- **Tab bar:** Home, Week, Day and Settings sit at the bottom, with a round **+** in the
  middle for quick add.
- **Details:** tapping an assignment slides its details up from the bottom. Drag the
  sheet down or tap outside it to close it.
- **Weekly planner:** on a phone, tap a day at the top to see its work, or swipe the
  list sideways to change day. In the iPhone app, swipe the row of dates to change week. To move an assignment, tap its calendar button and pick
  a day, or press and hold it and drag it onto a day. A tablet shows every day at once.
- **Daily planner:** tap an open time to add a block. Tap a block to change its start,
  length or status with big plus and minus buttons, or hold it and drag it. On a phone,
  **To plan** lists the day's work; tap the calendar button on one to give it time.

The layout is picked by device: a touch screen with no mouse gets the touch layout.
To choose yourself, use **Settings > Layout on this device**. That card shows on
phones, tablets and touchscreen computers.

## Record lectures

### Set up the lecture list

In **Settings > Semesters > Terms**, enter each term's first and last day of
class and any days off. Every class in that term with meeting days then lists each
lecture on its **Lectures** tab, numbered in order, with its recording and your notes
together. Click a lecture to open its page, or its notes to go straight to them.

### Install the Mac app

The Mac app needs an Apple silicon Mac (M1 or later), macOS 26 or later and Apple's free Command Line Tools
(`xcode-select --install`). From the project folder, run:

```bash
bash mac/build.sh
```

It installs CourseLoad in `~/Applications`. The first time, right-click it and choose
**Open**. Sign in with your CourseLoad server's address and account.

To make transcripts, open the **Record** tab in the Mac app (or **Settings > Recordings and notes**) and use **Set up transcription**.
Speaker labels use pyannote's model, so you need a free
[Hugging Face](https://huggingface.co) account: accept the terms on the
[community-1 model page](https://huggingface.co/pyannote/speaker-diarization-community-1),
make a read token, and paste it into the app. Setup downloads about 3 GB once.

### Try Liquid Glass on the Mac

**View > Style** switches the Mac app between **Classic**, which looks like the website, and
**Liquid Glass**, which is native. Your work, sign-in and recordings are the same in both, and
switching never stops a recording.

**CourseLoad > Settings > Appearance** has its colors and background. Edge, Bend, Cove, Rise, Swell, Dunes, Drift, Flare and Veil are strong and grainy; Soft Shapes, Glow, Prism and Map are pale; Still doesn't move; Blank is a plain color. Winter, String Lights, Village Lights, Midnight, Rose, Clover, Blossom, Summer Night, Moonlight and Harvest are for holidays and seasons, each with colors of its own; the **Holiday backgrounds** switch (**Holidays** on iPhone and iPad) hides them. Your Own is a photo or video you pick; it stays on that device and a video plays without sound. Sliders under them set opacity (lower is paler), color, softness, grain and speed, and light and dark mode each keep their own. The strong ones also remember their own colors. In the sidebar, the arrow beside a
class shows its parts.

**Effect**, below the backgrounds, adds snow, fireworks, hearts, clovers, petals, bats or leaves to Today, over any background. Drag along the snow to roll a ball, and stack up to three for a snowman. A click sets off a firework. Effects stop with Reduce Motion and in Low Power Mode. iPhone and iPad have the same choices under **Colors and Background**.

Liquid Glass does everything Classic does, including settings, imports and
semester setup. [design-b.md](design-b.md) lists it all. Palettes you make need a server updated on or after December 29, 2026.

| To | Do this |
|---|---|
| Go to anything, or search topics, transcripts and notes | Command-K, then type |
| Go to a page | Command-1 to Command-6, in the sidebar's order |
| Add files to a lecture | Click the paperclip on its page, or drop files anywhere on it. They're also under the class's **Study** tab, and study guides can use them |
| Make a study guide or plan | Open the class, then **Study**. **Make a Guide** opens a page where you pick the lectures, notes and files, the model and the instructions. The price is there before anything is sent |
| See today without opening the window | Click CourseLoad in the menu bar. Right-click for the plain menu |
| Find a class, assignment or lecture from anywhere | Search for its name in Spotlight |
| Add an assignment | Shift-Command-A |
| Plan an assignment | Drag it to a day, or pick it with the arrow keys and press Command with an arrow |
| Finish an assignment | Click its circle, or press Space |
| Keep an assignment open beside the page | Click it, then the arrows in the corner of its pop-up. Escape closes it |
| Hide Sunday | **View > Show Sunday in Week** |
| Set how far along you are | Click the assignment and drag the slider |
| Give work a time | In **Day**, drag it onto the day, or right-click it and choose **Give It a Time** |
| Move a time 15 minutes | Pick it with the arrow keys, then Command with an arrow |
| Hide the sidebar | Control-Command-S |
| Record | Click the microphone, or Shift-Command-N |
| Choose what's beside a lecture | Use the dropdown at the top of either side |
| Open a tab | Command-T. Control-Tab moves between them |
| Collapse a group | Click its heading. Option-click does all of them |
| Fix the transcript | **Fix Typos**, then type in it. Return saves a line, Escape puts it back |
| Have something explained | Select words in the transcript or summary and press **Explain** |
| Summarize | The Summary side shows each model's price before anything is sent |
| Start a note | Option-Command-N |
| Open Settings | Command-comma |
| Change the colors, or make your own | **Settings > Appearance** |
| Repeat an assignment, use a template or add notes to it | **More Options** in the New Assignment pop-up |
| See your week or day beside a family member's | The names at the top right of **Week** and **Day**, once one of you shares |

### Record or upload

- **In the Mac app:** open today's lecture and press **Record**, or use the menu bar icon
  or its keyboard shortcut. Press the star to mark an important moment.
- **From your phone:** record a Voice Memo, then use **Upload audio** on the lecture's
  page. A lecture can have several parts.

Transcription runs on your Mac when it's plugged in or above 40% battery, and the
Mac app shows the queue.

### Fix typos in a transcript

Press **Fix typos** above the transcript and click a line to correct it. With a mouse, you can
also use the pencil at the end of any line. **Listen** plays it from there. If the same misheard
words are in other lines of that lecture, CourseLoad offers to fix those too.

Search, downloads, Obsidian and anything you ask Claude for from then on use the corrected
words. A summary, topics or study guide you already have doesn't change. The original wording
is kept, so you can put a corrected line back. Transcribing the audio again replaces your
corrections, and it asks first.

### Summaries with Claude

Add your Anthropic API key in **Settings > Claude**, then press **Summarize with Claude**
on a recording. Nothing is sent until you press it.

- **Model and speed:** **Change model** shows each model's price for that transcript.
  **Batch** is half price and usually takes a few minutes; **Standard** is full price
  and takes about a minute. Set the default in **Settings > Claude**.
- **Instructions:** change the default in **Settings > Claude**, give a class its own
  under **Instructions for each class**, or change them for one recording when you
  re-summarize.
- **Edit:** press **Edit** on a summary to change it with Bold, Italic, Heading and list
  buttons. Re-summarizing replaces your edits, and warns you first.
- **Estimates:** the price on each button is worked out from the text that would be sent. The
  length of Claude's answer is a guess. Both get closer as CourseLoad learns from your own
  finished requests, and **Settings > Claude** shows the exact cost afterwards.
- **New models:** models and prices are part of CourseLoad, so a new one arrives with an
  update. **Settings > Claude** says when Anthropic has released one it doesn't have yet.
- **Usage:** **Settings > Claude** shows each summary's tokens and cost. Add the credit you
  buy in the Anthropic Console to see what's left.

### Topics, the emphasis meter and the concept map

With **Tag topics too** ticked next to Summarize (it's on by default and adds about a cent
with Sonnet batch), Claude also lists the concepts each lecture taught, how many minutes each
took, how strongly the professor stressed it (1 to 5 dots) and when. Lectures summarized
earlier can be tagged from their page, or all at once from the class's **Topics** tab in one
half-price batch. Topics keep one name across the semester, so later lectures add to them.

- **Topics tab:** each class's topics ranked by the emphasis meter, which weighs how strongly,
  how long and how often each came up, plus anything tied to a test. Open a topic to see every
  lecture moment for it. Press the pencil to rename it; use another topic's name to merge them.
- **Concept map:** the same topics as a graph. Lines are connections a lecture made. Hover to
  light up a topic's neighbors, click one to read about it, drag and scroll to explore, and
  tick **Show lectures** to add each lecture as a small node, like notes in Obsidian.
- **Lecture links:** an assignment's page shows **From your lectures**, the moments that cover
  topics its title and description mention. Add a topic by hand, hide one that doesn't fit, or
  press **Match with Claude** (Haiku, a fraction of a cent).
- **Explain it simpler:** select any text in a summary and press **Explain this** for a plainer
  explanation, an analogy or a worked example. Answers are saved under the summary.
- **Obsidian:** **Settings > Recordings and notes > Obsidian** downloads a vault of linked notes for every
  class or one term, and each class's Topics tab has its own download. Unzip it into your vault;
  times in the notes open the lecture in CourseLoad. In the Mac app, **Choose your vault** there
  instead to keep it up to date automatically: every 15 minutes while the app is open, it writes
  only the notes that changed into a CourseLoad folder in your vault. Notes you've edited in
  Obsidian are kept (delete one to get CourseLoad's version back), and notes for deleted
  lectures go to the Trash. To write your own notes in Obsidian too, see
  [Notes and Obsidian](#notes-and-obsidian).

## Notes and Obsidian

Each class gets a blank note for every lecture, made from its meeting days and the semester's
dates. Find them in the class's **Lectures** tab next to the recording, on each lecture's page,
or under **Notes** at the top. **New note** makes one of your own, in a class or in the
semester's General. A class's own notes are under **Other notes**, below its lectures.

- **Reading:** a note opens to read. Tick its checklist right there. **Edit** changes it, and
  **Done** goes back. A blank note opens ready to type in.
- **Writing:** buttons for bold, italic, headings, lists and six highlight colors, shown as you
  type. Select words first, or put the cursor in a word. Press the button again to take it off.
  With a keyboard: Cmd/Ctrl+B, I, and Shift+H for yellow. It saves as you type. With no signal
  it's kept on that device and sent later.
- **Code and formulas (Mac, iPhone and iPad, Liquid Glass; on iPhone and iPad, there are buttons over the keyboard):** select words and press Command-E for code, or
  Shift-Command-E for a formula. Formulas use the same writing as Obsidian (`$x^2$`,
  `$\frac{1}{2}$`) and are drawn once the cursor leaves them. Other apps show what you typed.
  For a block of code, type ``` and press Return, then type the code. Ending it with ``` or
  clicking below it both work. A language can go after the first ```, like ```` ```swift ````.
- **In Obsidian:** yellow is Obsidian's own `==highlight==`. The other colors are saved as
  `<mark>` tags, which Obsidian shows in color too.
- **When dates change:** blank lecture notes are added and removed to match. Anything you wrote
  in stays, on its own date.
- **Study guides:** notes since the last exam start out ticked, and count in the price shown.
- **Deleted notes** can be restored for 30 days, from the bottom of the Notes page.

**Set up Obsidian (Mac app):**

1. In **Settings > Recordings and notes > Obsidian**, under **Your notes, both ways**, press **Choose your
   vault**. Pick a vault you have, or make a new folder.
2. If it's a new folder, open it in Obsidian once with **Open folder as vault**.
3. CourseLoad makes a folder for each semester, with a folder for each class inside.

After that, something you write in Obsidian reaches CourseLoad a few seconds after you stop
typing, and notes from the website or a phone reach Obsidian within about 15 seconds. The Mac app
has to be open. If the Mac is off, your phone still has every note, and the vault catches up later.

- **What syncs:** text notes (`.md`, up to 1 MB) in the semester folders. Images and PDFs stay in
  Obsidian. Nothing else in the vault is read or changed.
- **The CourseLoad folder in each class** holds summaries and topics. It's written one way; ones
  you edit are left alone. With this on you don't need **Lectures only, one way**.
- **Changed in two places at once:** both are kept, the second as "(other copy)".
- **Folder names** follow your classes and semesters, so rename them in CourseLoad. Notes and
  your own subfolders can be renamed and moved in either place.
- **If many notes or a whole folder disappear**, syncing pauses and asks what you meant.

### Handwritten pages on iPad

With Liquid Glass on an iPad (iPadOS 26 or later), **New note** in Notes and on a class's Lectures
tab offers **Handwritten**. A lecture can have typed notes and handwriting: choose **Handwriting** for either side of the
lecture, or use the **Typed/Handwritten** switch above it in Notes. Write with the Apple Pencil;
fingers move the page, which grows as you go. The buttons at the top bring out or put away the pens, change the
paper, give the page the whole screen, and move or delete it. Pages work offline and upload when you're connected.

CourseLoad's search and Find in notes look through what you wrote, as well as the iPad could read it. The iPhone,
Mac, website and Android apps show the pages wherever your notes are, to read. The Mac app also puts each one in Obsidian: a
note with its words in the class's `CourseLoad/Handwriting` folder, showing a PDF kept in `PDFs` inside it.
Writing on those PDFs doesn't come back. Handwriting is never sent to Claude. It needs a server updated on or after
December 31, 2026.

## Exam study guides

Each class page has a **Study** tab with every exam and quiz in the class. Open one to
have Claude write a study guide for it.

- **What goes in:** the lectures since the exam before it are ticked to start with. Tick
  any others (for a final, press **All**). Pick **Summaries** (cheaper; a lecture with no
  summary uses its transcript) or **Full transcripts** (every detail, several times the
  cost).
- **My notes:** notes you've written since the exam before are ticked too. Blank ones are never
  sent.
- **Files (Liquid Glass):** files open inside the app. In a lecture, choose **File** at the top
  of either side to read one beside your notes or summary; it starts with that lecture's files, and the list next
  to it has the rest of the class. The clipboard button at the top of a class holds its **syllabus**. Choose a
  class's **icon** in Edit Class; until you do, it's guessed from the class's name. The same list has an **icon
  color** that's separate from the class's color. **Match Class** goes back to a soft shade of the class's color.
- **Class materials:** on the Study tab, add slides, readings, old exams and notes with
  **Add files** (PDF, PowerPoint .pptx, Word .docx or text) or **Paste text**, then tick
  them on the guide. Old exams help Claude write practice questions in the same style.
  Scanned PDFs and photos are kept but can't be read yet.
- **Cost first:** the price for the lectures, notes and materials you picked shows next to
  **Write study guide**, and **Change model** compares every model, batch and standard,
  like summaries. The real cost is listed in **Settings > Claude**.
- **Reading it:** lecture references like **Lecture 3 · 12:34** open that lecture at that
  moment. **Edit** changes the text, **Rewrite** writes it again, and **.md** and
  **Print** save a copy.
- **Share:** **Share** makes a read-only link anyone can open without an account. Name
  who it's for, choose how long it works, and see how many times it's been opened. The
  bin button turns a link off. People with a link see only that guide. If you use a
  Cloudflare Access policy, see [Let study guide share links through](deployment.md#let-study-guide-share-links-through).

## Change the look

**Settings > Appearance > Style** (iPhone and iPad, iOS or iPadOS 26 or later) switches between Classic and Liquid Glass. The app icon changes too, and iOS shows a message about it. For a dark icon in dark mode, hold an empty spot on the Home Screen, then **Edit > Customize > Dark > Auto**; this applies to every app. On iPad, everything is in the sidebar: tap the arrow beside a class for its parts, and the semester at the bottom for **Colors and Background**. In a lecture, tap the name at the top of either side to choose what it shows. On iPhone, tap the semester at the top left for **Colors and Background**. The widgets follow your colors, background and class icons. A class's page has a **Syllabus** button at the top right, and **More > Edit Class > Icon** changes its icon.

To make your own colors on iPhone, open **Settings > Appearance**, slide the colors to the end and tap **New**. Hold a palette to copy it. Search (top right) also finds topics, notes and words said in lectures.

**Settings > Appearance** has color palettes, heading and body fonts, and backgrounds. To
make your own palette, pick one and click **Customize a copy**. **Celebrations** turns
the small animation for finished exams, projects and cleared weeks on or off. The Liquid Glass style has its
own version, with the same switch in **Settings > Appearance**.

With a moving background (**Dot field** or **Drifting light**), it fades to a class's colors on
that class's pages, and blends your classes on Home, Week, Day, Notes and Recordings. Turn it
off with **Class colors in the background**. The opacity slider makes the dots or lights fainter
or stronger. **Card glow** sets how brightly cards light up under the cursor.

These choices are saved in your browser, so set them on each device you use.
