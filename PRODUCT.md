# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Users

**Primary:** a busy university student, the owner, who uses CourseLoad every day across a Mac, an iPhone and an iPad. They plan at a desk, check what's next between classes, and record while sitting in a lecture.

**Secondary:** family members with their own accounts on the same server, on iPhone, Android or a Windows PC. They didn't build it and need it to make sense without explanation.

**Also welcome:** other students who self-host it from the public repo. When a choice can't suit everyone, the order above decides.

## Product Purpose

CourseLoad is a self-hosted homework tracker, planner and lecture recorder. It has two halves of equal weight, and neither gives way to the other:

- **Planning:** see what's due, choose the day to work on it, and know what to do today.
- **Lectures:** capture every class, then turn it into transcripts, notes, summaries, topics and study guides.

Success means the student opens it and knows what to do, and never loses a lecture.

## Positioning

- Assignments, planning, lecture recordings and notes live in one place and link to each other: an assignment can show the lecture moments that cover it.
- It runs on the owner's own server, and transcription runs on their own Mac.
- Nothing goes to Claude without a button press. The cost is shown first, and only text is sent, never audio. Handwriting is never sent at all.

## Operating Context

- **School sources:** Canvas and BYU Learning Suite calendar feeds, CSV and XML import.
- **Other tools:** Google Calendar (read only) and Obsidian (notes sync both ways through the Mac app; summaries, topics and handwritten pages export one way).
- **Rhythms:** a morning digest, planning the week, blocking out the day, recording in class, reviewing before exams, and setting up or wrapping up a semester.
- **In a lecture:** the phone may be recording with its screen off, and there may be no signal.
- **Family:** members can choose to share their classes, week or day and see times they're both free.

## Capabilities and Constraints

**Surfaces**

| Surface | How it's built |
|---|---|
| Website, desktop layout | React, in `frontend/src/pages` and `frontend/src/components` |
| Website, touch layout | React, in `frontend/src/touch`; also an installable web app |
| Mac app | Two styles. Classic (A): the website in a native window. Liquid Glass (B): native pages for everything (see `docs/design-b.md`). Both have the recorder, menu bar and hotkeys |
| iPhone and iPad app | Fully native SwiftUI, with widgets and a Live Activity. The same two styles; Liquid Glass on iPad is laid out like the Mac |
| Android app | Two styles. Classic: the touch website, plus native sign-in, tab bar, recorder and notifications. New: native pages laid out like the iPhone's Liquid Glass, for everything |
| Windows app | Native pages for everything, laid out like the Mac's Liquid Glass, and the recorder. No transcription, Obsidian or menu bar. The new design only. Kotlin shared with Android |

- `docs/iphone-native/PARITY.md` lists which app has which feature. A shared feature changes in every app it belongs in.
- Desktop and touch are separate layouts, so a new page needs a route in both. The iPhone app must be ported by hand.
- People choose from 18 color palettes (light and dark; Liquid Glass has its own set), make their own, and change fonts and background. Screens must work in all of them, so general UI uses theme colors, never fixed ones.
- Web Record works only inside the Mac app (the Windows app has its own recorder); other browsers offer an upload.
- iOS doesn't allow recording to start in the background, so the Action button opens the app first.
- Saved pages can be read offline on the web and iPhone. Notes can be written and iPhone recordings made offline, and handwritten pages work offline on iPad. Other iPhone edits made offline are undone with a message.
- The server is small: one container, one worker, SQLite. The iPhone app may be older or newer than the server.

- **Handwriting:** pages are written on iPad in Liquid Glass (iPadOS 26 or later) with Apple's own pens, never a custom one. Every other app shows them to read only. A lecture can have typed and handwritten notes. The words are read on the iPad so search finds them, and are never sent to Claude or used in study guides.

**Terms used in the product:** class, assignment, to-do (private, not schoolwork), term or semester, lecture, recording, transcript, summary, topic, emphasis meter, concept map, study guide, study plan, template, morning digest, note (typed or handwritten).

**Planned, not built:** writing on files such as PDFs and slides.

**Undecided:** Anki export, a calendar feed of due dates, syncing palette and fonts between devices, and an API key expiry reminder.

## Brand Commitments

- The name is CourseLoad. The Docker service is still called `homework-tracker` on purpose.
- Logo: `docs/images/logo.svg`, with app icons in `frontend/public/`.
- Two looks, one product. The website and Classic keep a warm "boho" identity. Liquid Glass is a separate design for Mac, iPhone and iPad; Android's New style and the Windows app have its layout and colors on Frost surfaces instead of glass. Neither is changed to match the other. Both share the name, logo, terms, class colors and plain wording.
- Neither look should seem AI-generated.
- Plain words. No emojis.
- Almost no helper text: titles carry it. Don't explain what a page shows, how it works or how to use it. Keep one short sentence only for a problem and its fix, what a delete or replace loses, a cost, or who can see something.
- Careful alignment, spacing and text wrapping.

## Evidence on Hand

- Guides: `README.md`, `docs/usage.md`, `docs/deployment.md`, `docs/maintenance.md`, `docs/iphone.md`, `docs/android.md`, `docs/windows.md`.
- Demo data for a local test server: `ios/tools/seed_demo.py`. Sample import: `sample_assignments.xml`.
- There are no testimonials, user counts, benchmarks or press. Don't invent any.
- Never use real accounts, school data or lecture content as sample material. This repo is public.

## Product Principles

1. **Never lose a lecture.** Recordings are saved on the device first and kept until the server confirms them.
2. **No surprises.** Show the cost before spending, share nothing until it's turned on, and never overwrite the user's own work when syncing.
3. **Planning and lectures are equals.** Improving one must not bury the other.
4. **One product, several devices.** Keep features, names and wording matched across both looks, and let each device use the controls its users already know.
5. **Local and low cost first.** Run on the owner's hardware where possible.

## Accessibility & Inclusion

No formal standard has been chosen. Existing practice to keep:

- The website respects the reduced motion setting.
- Check light and dark on every surface, and the largest text size on iPhone and iPad.
- Check iPad in portrait and landscape.
