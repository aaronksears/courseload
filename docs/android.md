# CourseLoad for Android

One app with all of CourseLoad in it, plus a recorder that keeps going with the
screen off and works with no signal. It needs Android 10 or newer.

The app shows your server's website, with its own tab bar (Home, Week, +, Day,
**Record**). The Record tab, uploads, the morning digest and updates are native.

## Styles

**Settings > This app** switches between **Classic** (the default) and **New**. New is laid
out like Liquid Glass on iPhone, with Frost surfaces in place of glass: tabs for Today, Week,
Add, Lectures and Notes, and recording from the microphone at the top or the strip above the
tabs.
[design-b.md](design-b.md#android) lists them. Switching doesn't interrupt a recording.
To go back, use the semester menu > **Colors and Background > Style**.

## Put it on a phone

1. On the phone, open your CourseLoad address in Chrome and sign in.
2. Go to **Settings > Install on your phone** and tap **Download the Android app**.
   (The button appears once the server's owner has published the app, see below.)
3. Open the downloaded file. Android asks you to allow installs from Chrome the
   first time.
   - **Samsung:** if a message says Auto Blocker stopped it, turn that off in the
     phone's **Settings > Security and privacy > Auto Blocker**, install, and turn
     it back on.
4. Go back to the website and tap **Open it**. The server address is filled in. Sign
   in with your usual username and password.
5. On the **Record** page, tap **Allow long recordings**, so Android doesn't stop a
   lecture to save battery.
   - **Samsung:** also add CourseLoad under **Settings > Battery > Background usage
     limits > Never auto sleeping apps**.
6. For the digest, go to **Settings > Morning digest** in the app and tick
   **This phone**.

Test it with a full-length recording, with the screen off, before relying on it for a
real class.

## Recording

- Start with the app open. Android doesn't let any app turn on the microphone from
  the background. After that, lock the phone or use other apps.
- The notification has **Pause**, **Mark** and **Stop**, on the lock screen too.
- Long-press the app's icon for a **Record** shortcut.
- Audio is written to the phone as it's recorded. If the app or phone dies, what was
  recorded up to then is kept, and uploads the next time the app opens.
- A phone call takes the microphone. Recording waits, says so, and carries on after.
- Uploads resume where they left off. In **Settings > This app** you can keep them to
  Wi-Fi, or wait until the recording ends.
- Recordings upload only to the account that made them. Uninstalling the app deletes
  any that haven't uploaded.

## Build and publish (server owner)

You need a JDK and the Android SDK once. On a Mac with Homebrew:

```bash
brew install openjdk@21
brew install --cask android-commandlinetools
export JAVA_HOME=/opt/homebrew/opt/openjdk@21
/opt/homebrew/share/android-commandlinetools/cmdline-tools/latest/bin/sdkmanager \
  "platforms;android-37.2" "build-tools;36.0.0"
```

Then, whenever the app changes (commit first, since the build number counts commits):

```bash
bash android/build-apk.sh --publish
```

It asks for your server's address and your CourseLoad sign-in. Phones that already
have the app offer the update the next time it's opened.

**Samsung:** Auto Blocker stops every update. Turn it off in **Settings > Security and
privacy > Auto Blocker**, update, then turn it back on.

**The phone installs an older build than the server has:** Cloudflare kept the old file.
Open `https://your-server/android/CourseLoad.apk?build=12`, with the newest number.

### Back up the signing key

The first build makes a signing key in `android-signing`, **next to** this repository
and never inside it. Keep a copy of that folder somewhere safe and private. Android
only installs updates signed with the same key. Without it, everyone would have to
uninstall the app first, which deletes recordings that haven't uploaded.

## Good to know

- **Google's developer verification.** Google plans to require apps installed outside
  the Play Store to come from a registered developer,
  [worldwide from 2027](https://support.google.com/android-developer-console/answer/16561738).
  If a phone refuses the app because of this, the owner has to register. Installing
  over USB with `adb install` isn't affected.
- **Cloudflare Access** in front of the site isn't supported.
- **Not in the app:** widgets and lining up whiteboard photos by the time they were
  taken. You can still add photos on the recording's page.
- **Plain http** is only accepted for addresses on your home network.

## How it's put together

Shared with the [Windows app](windows.md): `kotlin/core` (data, saving, quick add, uploads; no
screens; `Adts.kt`, `Journal.kt`, `Upload.kt` and `Schedule.kt` are here) `kotlin/look`
(colors, controls, backgrounds, icons, celebrations) and `kotlin/pages` (pages and sheets both use).

| Part | File in `android/app/src/main/java/com/aaronksears/courseload/` |
|---|---|
| Screens, tab bar, messages from the website | `MainActivity.kt`, `ui/` |
| The website inside the app | `WebHost.kt`, with `frontend/src/lib/androidApp.js` on the page |
| Recording | `Recorder.kt`, `RecorderService.kt`, `Adts.kt` |
| Saved recordings and uploads | `Journal.kt`, `Upload.kt`, `Uploader.kt` |
| Class now and lecture numbers | `Schedule.kt` |
| The New style's pages | `frost/` and `kotlin/pages`, started and saved by `Planner.kt` |
| Lecture playback | `LecturePlayer.kt` |
| Writing in a note | `frost/NoteEdit.kt`, on the rules in `kotlin/core` (`Notes.kt`, `NoteText.kt`, `MathText.kt`) |
| Digest, updates, sign-in | `Digest.kt`, `Updates.kt`, `Session.kt` |

`./gradlew :app:testDebugUnitTest :core:test :look:desktopTest :pages:desktopTest` in `android/` runs the tests.
`build-apk.sh` runs them too.
