<div align="center">
  <img src="docs/images/logo.svg" alt="" width="96" height="96">
  <h1>CourseLoad</h1>
  <p>A self-hosted homework tracker and weekly planner that syncs with Canvas and BYU Learning Suite, with native Mac and iPhone apps, lecture recordings, transcripts and Claude summaries.</p>
  <p>
    <a href="#getting-started">Getting started</a> ·
    <a href="docs/usage.md">Usage</a> ·
    <a href="docs/deployment.md">Deployment</a> ·
    <a href="docs/maintenance.md">Maintenance</a>
  </p>
</div>

CourseLoad puts the assignments from all your classes in one place and lets you
plan which day you'll work on each one. It runs in a small Docker container on your
own computer or server, and each person gets their own account. Use it in a browser, or
in the apps for Mac, iPhone, iPad, Android and Windows.

## Apps

| App | What it is | Needs |
| --- | --- | --- |
| Website | Everything except recording, with separate desktop and touch layouts. Installs to a phone's home screen | Any current browser |
| Mac | Native, with a lecture recorder, transcripts made on the Mac, Obsidian sync and a menu bar panel | Apple silicon; macOS 26 to build |
| iPhone and iPad | Native, with a recorder that runs with the screen off, widgets, a Live Activity and Action button controls. The [iPhone guide](docs/iphone.md) covers installing it | iOS or iPadOS 18 |
| Android | The touch website plus a native recorder and notifications. See the [Android guide](docs/android.md) | Android 10 |
| Windows | Native pages for everything, and a recorder. See the [Windows guide](docs/windows.md) | Windows 10 |

The Mac, iPhone and iPad apps have two styles. **Classic** looks like the website.
**Liquid Glass** is a separate design made with Apple's own glass, with its own palettes,
moving backgrounds and page layouts, and needs macOS, iOS or iPadOS 26.
[What's in it](docs/design-b.md).

## Features

- **Weekly planner:** drag assignments onto the day you want to do them.
- **Daily planner:** block out time for each assignment on a timeline.
- **Recurring assignments and templates:** set up weekly quizzes or a lab report
  with its usual steps in one go.
- **Semester setup:** add a term's classes, links, feeds and colors in one flow.
- **Workload heatmap:** spot your heaviest weeks early.
- **Keyboard shortcuts:** press `?` to see them; change them in Settings.
- **Dashboard:** see every class in one list and calendar.
- **Canvas and Learning Suite sync:** new and changed assignments come in
  automatically, and you choose which courses to include.
- **Google Calendar:** see campus events and appointments in your day, week and dashboard.
- **Shared schedules:** family members can choose to share their classes, week or day,
  side by side with the times you're both free.
- **Spreadsheet import:** add a whole semester from a CSV file.
- **Assignment details:** track progress, keep a checklist and attach files.
- **To-do list:** private to-dos outside school, shown in your week and day.
- **Semesters:** filter by term and archive classes when they're over.
- **Themes:** choose a color palette or make your own, and change the fonts and
  background.
- **Morning digest:** a notification each morning on your phone and Mac with today's
  plan, what's due soon and your classes.
- **Server health:** disk space, backups and tunnel status in Settings.
- **Wrap up a semester:** download a term as one zip per class, then delete its photos.
- **Updates from the app:** install new versions from Settings on a Linux server.

### Lectures

- **Every lecture listed:** set a term's first and last day and its days off, and each
  class page lists every lecture of the term. Click one to open its page, recorded or
  not. Class times in the daily planner open their lecture too, and stop showing once
  the term ends.
- **Record in the apps:** on a Mac, iPhone, iPad, Android phone or Windows PC. Mark important moments
  as you go. Audio is saved on the device first, so a room with no signal loses nothing.
- **Upload instead:** add audio from Voice Memos or anywhere else, in several parts if needed.
- **Transcripts on your own Mac:** Whisper large-v3-turbo writes the transcript and
  pyannote labels who's speaking, both running on the Mac's GPU. Rename speakers, search
  every transcript, and click any line to play from there.
- **Claude summaries:** press Summarize to send a transcript to Claude with your own
  Anthropic API key. Pick the model and batch (half price) or standard, with the cost
  shown first. Set instructions for all lectures or for each class, and edit a summary
  with a formatting toolbar. Times in a summary play the lecture from that moment.
- **Topics:** Claude tags each lecture with the concepts it taught, how long each took and
  how strongly the professor stressed it (along with the summary, or for a whole class in one
  batch). Browse a class by topic, and see every lecture moment for each one.
- **Emphasis meter:** a class's topics ranked by how often and how strongly they came up, as a
  guide to what to study first.
- **Concept map:** an Obsidian-style graph of how a class's topics connect.
- **Lecture links on assignments:** an assignment shows the lecture moments that cover its
  topics, matched by its words, picked by you, or picked by Claude.
- **Explain it simpler:** select any text in a summary for a plainer explanation, an analogy
  or a worked example.
- **Files:** keep slides and readings with a lecture, and a syllabus with a class. In Liquid
  Glass they open inside the app, beside your notes or the transcript.
- **Notes:** a blank note for every lecture, plus your own, on the web and phone, even with no
  signal. The Mac app keeps them in step both ways with an Obsidian vault.
- **Obsidian export:** download lectures as a vault of linked notes, one per lecture and one
  per topic, so Obsidian's graph view shows the same web. The Mac app can keep your vault up to
  date automatically.
- **Exam study guides:** Claude writes a guide for each exam from the lectures since the
  last one, plus your notes, slides, readings and old exams you add to the class, with the cost shown
  first. Share a guide with a classmate by a read-only link that needs no login, and turn
  it off any time.
- **Usage and credit:** see what each summary cost, monthly totals, and roughly how
  many summaries your credit has left.

## Built with

- **Frontend:** React, Vite, Tailwind CSS and dnd-kit
- **Backend:** Python, FastAPI, SQLAlchemy and SQLite
- **Deployment:** Docker Compose, with an optional Cloudflare Tunnel
- **Mac app:** Swift, SwiftUI and AppKit, with Whisper (MLX) and pyannote for transcripts.
  Classic shows the web app; Liquid Glass is native
- **iPhone and iPad app:** SwiftUI, WidgetKit and App Intents, sharing its data code with the Mac app
- **Android app:** Kotlin around the touch website, with a native recorder
- **Summaries:** the Claude API (Message Batches or standard requests)

## Getting started

These steps run CourseLoad on your own computer. To keep it running on a server,
see the [deployment guide](docs/deployment.md).

### Prerequisites

- [Git](https://git-scm.com/downloads)
- [Docker](https://docs.docker.com/get-started/get-docker/) with the Compose plugin,
  which Docker Desktop includes

On Windows, run the commands in Git Bash, which comes with Git.

### Installation

1. Start Docker, then download the project:

   ```bash
   git clone https://github.com/aaronksears/courseload.git
   cd courseload
   ```

2. Create a settings file with your own secret key. Run this only once.

   ```bash
   echo "SECRET_KEY=$(openssl rand -hex 32)" > .env
   ```

   Don't skip this. The default key is readable in this repo, and anyone who has the
   key could forge a login.

3. Build and start the app:

   ```bash
   docker compose up -d --build homework-tracker
   ```

   `homework-tracker` is the app's service name in Docker. A warning that
   `TUNNEL_TOKEN` isn't set is fine.

4. Open <http://localhost:8000> and click **Create an account**.

## Usage

1. Add your classes from the dashboard.
2. Bring in assignments: connect Canvas or Learning Suite in **Settings**, import a
   CSV file, or add them by hand.
3. Open the weekly planner and drag each assignment onto the day you'll do it.

The [usage guide](docs/usage.md) covers syncing, spreadsheets, semesters and themes,
and [recording lectures](docs/usage.md#record-lectures).

## Configuration

Settings go in `.env`, one per line. Run the start command again after changing them.

| Setting | Default | Description |
| --- | --- | --- |
| `SECRET_KEY` | An insecure placeholder | Signs logins. Always set your own. |
| `APP_TIMEZONE` | `America/Denver` | Time zone for Canvas due times |
| `SYNC_INTERVAL_HOURS` | `4` | Hours between automatic syncs; `0` turns them off |
| `CALENDAR_REFRESH_MINUTES` | `30` | Minutes between checks of Google Calendar links; `0` turns them off |
| `ALLOW_REGISTRATION` | `false` | `true` lets anyone create an account. Otherwise they can only request one, and you approve it in Settings. The first account always works. |
| `UPDATE_ADMINS` | The first account created | Usernames allowed to update the app, separated by commas |
| `TUNNEL_TOKEN` | None | Token for the optional [Cloudflare Tunnel](docs/deployment.md#put-it-on-your-own-web-address) |

## Documentation

- [Usage](docs/usage.md): syncing, importing, planning, themes and recording lectures
- [iPhone and iPad](docs/iphone.md): installing, recording and widgets
- [Android](docs/android.md): installing, recording and building the app
- [Windows](docs/windows.md): the same, for a PC
- [Deployment](docs/deployment.md): Proxmox, home network access and your own web address
- [Maintenance](docs/maintenance.md): updates, backups, moving to a new machine and
  troubleshooting
- For contributors: [features by app](docs/iphone-native/PARITY.md),
  [Liquid Glass](docs/design-b.md), [its design rules](DESIGN.md) and
  [the product](PRODUCT.md)

## Project structure

```
backend/             FastAPI app
frontend/            React app
ios/                 The iPhone and iPad app and its widgets (Swift). Core/ and Glass/ are shared with the Mac app
mac/                 The Mac app (Swift) and its transcription engine (Python)
android/             The Android app (Kotlin)
windows/             The Windows app (Kotlin)
kotlin/              What those two share
docs/                Guides
scripts/             Server update scripts
docker-compose.yml   The app and the optional Cloudflare Tunnel
Dockerfile           Builds the frontend and packages it with the backend
```

Your database and uploaded files are stored in `data/`, which the app creates when it
first starts. That folder and `.env` are never committed.

## Contributing

Bug reports and suggestions are welcome in
[Issues](https://github.com/aaronksears/courseload/issues). For a code change, fork
the repo, make the change on a branch and open a pull request.

## License

CourseLoad is available under the [MIT License](LICENSE).
