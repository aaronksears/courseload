# CourseLoad for Windows

The whole app in a native window, laid out like Liquid Glass on the Mac, with Frost surfaces
in place of glass. It records lectures too. It needs 64-bit Windows 10 or 11.

## Put it on a PC

1. Open `https://your-server/windows/CourseLoad.msi` and run the file. (It's there once the
   server's owner has published the app, see below.)
2. The installer isn't signed, so Windows may say **Windows protected your PC**. Choose
   **More info > Run anyway**. It installs for your Windows account only, without an administrator.
3. Open CourseLoad and sign in with your server's address and your usual username and password.

Updates are offered inside the app. Updating closes it, installs, and opens it again. A
recording has to be stopped first.

## Recording

- The microphone button at the top, or Ctrl+Shift+N. Pick the class and the microphone.
- It keeps going minimized, and stops the PC from going to sleep on its own.
- **Closing a laptop's lid still usually puts it to sleep.** What was recorded up to then is kept,
  the app says what happened, and recording carries on after it wakes.
- If the microphone is unplugged, it waits and carries on when one is back.
- Audio goes to the disk as it's recorded, and uploads resume where they left off. What hasn't
  uploaded is sent the next time the app is open.
- Transcribing still happens on the Mac.

Record a full-length class once before relying on it.

## Keyboard

| Keys | Does |
|---|---|
| Ctrl+1 to 6 | The pages in the sidebar |
| Ctrl+Shift+A | Add an assignment |
| Ctrl+K | Search |
| Ctrl+Shift+N | Record |
| Ctrl+R | Refresh |
| Alt+Left, Alt+Right | Back and forward |
| Esc | Close what's open |

## Not in the Windows app

Transcription, Obsidian, reminders, an icon by the clock, more than one window, and undo
for everything (moving and finishing an assignment have Undo). Creating an account opens the website.

Windows' own screen reader, Narrator, doesn't work well with the toolkit the app is built on.
NVDA does, after turning on Java Access Bridge. **Not tried with CourseLoad yet.**

## Build and publish (server owner)

GitHub builds the installer after every change (`.github/workflows/windows.yml`). On a real
Windows computer, it runs the tests, installs the app, opens it, updates it and photographs it. The
pictures are under **Actions** on the repository's page.

To put the newest one on your server:

```bash
bash windows/publish.sh
```

It needs GitHub's tool (`brew install gh`, then `gh auth login`), and asks for your server's
address and your CourseLoad sign-in. Update the server first if it's from before this app.

To build it on a Windows PC instead: a JDK 21, then `gradlew :windows:packageMsi` in `android\`.

## How it's put together

Kotlin and Compose, sharing `kotlin/core` (data, saving), `kotlin/look` (colors, controls,
backgrounds) and `kotlin/pages` (pages and sheets that are the same on a phone) with Android.
It's a module of the Gradle project in `android/`.

| Part | File in `windows/src/main/kotlin/com/aaronksears/courseload/` |
|---|---|
| Window, one copy at a time, crash log | `Main.kt` |
| Sidebar, toolbar, sign-in, shortcuts, recording panel | `Shell.kt` |
| Pages | `TodayPc.kt`, `WeekPc.kt`, `DayPc.kt`, `WorkPc.kt`, `StudyPc.kt`, `Jump.kt` (search) |
| Pieces they share | `Kit.kt` |
| Writing in a note | `NotePad.kt` |
| Sign-in (encrypted by Windows), settings, web requests | `Pc.kt` |
| Recording and uploads | `Recorder.kt` |
| Sound, through Windows' Media Foundation; playing | `Media.kt`, `Player.kt` |
| Files, updates | `Desk.kt` |

Settings, recordings and `log.txt` are in `%LOCALAPPDATA%\CourseLoad Data`. The app itself is in `CourseLoad` beside it, which
installing and uninstalling can empty, so nothing of yours may go there.

`./gradlew :windows:test` in `android/` runs the tests, on a Mac too, where `afconvert` stands in
for Windows' sound tools.

### Pictures without a PC

`Pictures.kt` uses the real app off screen: it opens pages, clicks, drags, types and saves
pictures. Start a throwaway server with `ios/tools/seed_demo.py`, never a real one, then:

```bash
COURSELOAD_PICTURES=/tmp/shots/script.txt COURSELOAD_HOME=/tmp/shots/home \
  ./gradlew :windows:test --tests '*Pictures*'
```

`windows/pictures.txt` is an example script, and `Pictures.kt` has every command. The pictures
land in `ui` beside the script; make that folder first.
