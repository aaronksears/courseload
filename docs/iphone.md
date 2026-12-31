# CourseLoad for iPhone and iPad

All of CourseLoad (planner, assignments, classes, lectures, notes, study guides, Settings),
built natively. It records lectures with the screen off, shows them on the Lock Screen and
starts from the Action button. It talks to your CourseLoad server, keeps a copy of your data
for when you're offline, and opens every CourseLoad link inside the app.

It needs iOS or iPadOS 18. **Settings > Appearance > Style** switches between **Classic**, which
matches the website's phone layout, and **Liquid Glass**, which needs version 26.

## What it does

- **Record with the screen off.** Pick the class (it guesses the one meeting now)
  and press Start. Lock the phone; recording keeps going. Audio is saved on the
  phone first and uploaded in pieces as it goes, so a classroom with no signal
  loses nothing. Phone calls and Siri pause it, and it resumes on its own.
- **Live Activity.** The lock screen and Dynamic Island show the class, the
  running time, and Pause/Resume and Mark buttons. The microphone's level meter is
  in the app.
- **Action button.** Settings > Action Button > Controls > **CourseLoad: Record
  lecture**. First press asks to open CourseLoad (iOS won't let an app start the
  microphone from the background) and recording starts when you tap Continue.
  Later presses mark important moments without opening the app. To skip the
  question, pick **CourseLoad: Open & record** instead; every press then opens the
  app. Both controls also work in Control Center and on the Lock Screen.
- **Start recording widget.** Shows the class a tap will record (the one meeting
  now, with its lecture number and time) and what's up next. One tap opens
  CourseLoad and starts recording, or marks a moment if it's already recording.
  Sizes: small and medium (medium lists the next three meetings) on the Home
  Screen, and a rectangular or round one on the Lock Screen. Siri: "Record lecture in
  CourseLoad", "Mark important in CourseLoad", "Stop CourseLoad recording",
  "What's due in CourseLoad".
- **Dark-room mode.** A black screen with a dim red timer, a big Mark button and
  the brightness turned all the way down. Hold "Hold to exit" to leave. Turn on
  "Start in dark-room mode" in Settings to use it every time.
- **Whiteboard photos, after class.** Take photos with the normal Camera during
  class. Nothing uploads then. Afterwards, tap **Add photos from this class**
  (right after stopping, or from Lectures). CourseLoad finds the photos taken
  between the start and end of the recording, you untick any you don't want, and
  each one is pinned to the moment it was taken. On the lecture page in CourseLoad
  they appear as a strip above the summary and as ticks on the player; click one
  to see it, caption it, or play from that moment.
- **The rest of CourseLoad.** In Classic, the tabs are Home, Week, **+** (quick add,
  typed the way you'd say it: "essay for Writing due Friday"), Day and Record, and the
  top bar has search, your recordings, notes, the term filter and Settings. In Liquid Glass
  they're Today, Week, **+**, Lectures and Notes; Week shows a day as a list or a timeline,
  and the semester at the top left opens Settings. Settings covers terms and
  semester setup, syncing Canvas and Learning Suite, importing a spreadsheet, appearance,
  templates, the morning digest, recording, Claude, your account and server health.
  Without a connection you can read what's saved and write notes. Other changes need a
  connection, and are undone with a message if they can't be saved.
- **iPad.** Liquid Glass is laid out like the Mac app: a sidebar, a column for each day of
  the week, and two sides on a lecture that can each show the transcript, notes, summary,
  topics or a file. A narrow window uses the iPhone's layout.
- **Today widget.** Today's calendar events, assignments and to-dos. Home Screen
  (small, medium, large, and extra large on an iPad) and Lock Screen (rectangular,
  inline, circular). It changes through the day: an event leaves when it ends, and
  an assignment whose time has passed moves below what's still to come, marked late
  until you finish it. If they don't all fit, it says how many more there are.
  It lists work due or planned for today, and to-dos dated today or earlier. Tap an
  assignment to open it, or anywhere else for the Day tab.
  On the Home Screen, tap a to-do's circle to check it off without opening the app. It
  stays checked for about a minute, so you can tap again to undo, then leaves. This
  needs a connection. Assignments are checked off in the app.
- **Due Soon widget.** Home Screen (small, medium, large) and Lock Screen
  (rectangular, inline, circular). Tap an assignment to open it. The Mac
  app's menu bar shows the same list, with a count of what's due today.

## How it stores things

Audio stays as recorded (AAC, about 43 MB an hour). Photos are shrunk to about
2400 pixels on the long side, around half a megabyte each.

On the server, audio is in `data/recordings/<you>/` and photos are in
`data/recordings/<you>/photos/<recording>/`. These folders use ids, so renaming
a class or a lecture never breaks anything. When you download a term's files, they
come out arranged by class and lecture with readable names.

## Install option 1: Xcode (simplest, every 7 days)

You need Xcode (already on your Mac) and a free Apple ID.

1. Plug your iPhone into the Mac and tap **Trust**.
2. On the iPhone: Settings > Privacy & Security > **Developer Mode** > on. It restarts.
3. Open `ios/CourseLoad.xcodeproj` in Xcode.
4. Xcode > Settings > Accounts > **+** > Apple ID, and sign in.
5. Click the **CourseLoad** project in the sidebar. For both the **CourseLoad** and
   **CourseLoadWidgets** targets, open Signing & Capabilities and pick your
   "(Personal Team)" under Team. (To make this stick, create
   `ios/Config/Local.xcconfig` with `DEVELOPMENT_TEAM = <your team id>`.)
6. Pick your iPhone at the top of the window and press **Run** (⌘R).
7. The first time, the iPhone says the developer isn't trusted: Settings > General >
   VPN & Device Management > your Apple ID > **Trust**.

The app stops opening after 7 days. It reminds you the day before and a couple of
hours before (Settings in the app shows the date). The 7 days count from when Xcode made
its signing files, and pressing Run again before they expire reuses them. To start another
7 days, run `bash ios/renew-install.sh`, then plug in and press Run. Your recordings
are safe because they live on the server, and anything not yet uploaded stays on
the phone. If Xcode says the bundle id is taken, set
`BUNDLE_ID_PREFIX = com.<something-unique>.courseload` in `Local.xcconfig`.

## Install option 2: SideStore (refreshes itself over Wi-Fi)

SideStore signs apps on the phone with your free Apple ID and renews them in the
background, so you rarely think about the 7 days. Setup takes about 20 minutes.
The steps change now and then, so check
[SideStore's install guide](https://docs.sidestore.io/docs/installation/prerequisites)
if something here doesn't match.

**One-time setup**

1. On the iPhone, install **LocalDevVPN** from the App Store, open it, tap
   Connect and allow the VPN. It runs only on the phone; nothing leaves it.
2. On the Mac, download **iloader** from its GitHub releases page (linked from the
   SideStore guide) and open it.
3. Plug the iPhone in, tap Trust, and enter your passcode.
4. In iloader, click Refresh, sign in with your Apple ID, approve the sign-in on
   your phone and enter the code. When the phone's name turns blue, install
   **SideStore (Stable)**. iloader also puts the pairing file on the phone, which
   is what lets SideStore sign apps by itself later.
5. On the iPhone: Settings > General > VPN & Device Management > trust your Apple
   ID. Then Settings > Privacy & Security > **Developer Mode** > on, restart, and
   confirm.
6. Connect LocalDevVPN, open SideStore, allow local network and notifications, and
   sign in with your Apple ID inside SideStore.

**Install CourseLoad**

1. On the Mac, in your homework-tracker folder: `bash ios/build-ipa.sh`. It
   makes `ios/build/CourseLoad.ipa` (unsigned; SideStore signs it).
2. AirDrop the .ipa to your iPhone (or save it to iCloud Drive).
3. Connect LocalDevVPN, open SideStore > My Apps > **+**, and choose the .ipa.

**From then on.** SideStore refreshes CourseLoad in the background when the VPN is
connected. Open SideStore about once a week to be safe.

**Updates in one tap.** Instead of AirDropping each new build, publish it to your
CourseLoad server:

```bash
bash ios/build-ipa.sh --publish
```

It asks for your server's address and your CourseLoad sign-in (only the server's
owner can publish; set `COURSELOAD_SERVER` to skip the address, and `NOTES="..."`
to say what changed). CourseLoad on the iPhone then shows "Build N is ready" at
the top of Home and in Settings > This app, with an **Install** button that opens
SideStore on the new build. Tap **Add source** there once, too: it adds your
server's `/ios/source.json` to SideStore, so SideStore lists new builds itself.
Your sign-in and any recordings waiting on the phone are kept.

The source and the .ipa are public (SideStore can't sign in), but the app is
built from this public repository and holds none of your data.

**Limits of a free Apple ID.** Three sideloaded apps at a time, counting SideStore
itself, and ten app ids a week. CourseLoad uses two (the app and its widgets), so
an install or refresh uses two of the ten.

## First run

1. Open CourseLoad and sign in with your CourseLoad address (for example
   `homework.yourdomain.com`), username and password. The app keeps you signed in
   for a year.
2. If your site is behind a Cloudflare Access policy, open "Cloudflare Access" on
   the sign-in screen and paste a service token (Zero Trust > Access > Service
   credentials, then add it to your app's policy as a "Service Auth" rule).
3. Allow the microphone when you first record, and Photos when you first add
   photos. Choosing "Limited" access works too, but then CourseLoad only sees the
   photos you've allowed.
4. Set up the Action button and add the Today and Due Soon widgets (see above).

Update the server first (**Settings > Server > Update now**), so it has what the new app needs.
