---
name: CourseLoad Design B
description: Class colors as soft, drifting inks behind Liquid Glass controls and near-solid sheets of text. Native Apple apps only.
colors:
  accent-light: "#4353C4"
  accent-dark: "#9FACFF"
  on-accent-light: "#FFFFFF"
  on-accent-dark: "#15183A"
  pill-dark: "#454B6C"
  ink-light: "#20233A"
  ink-dark: "#ECEDF6"
  quiet-light: "#4A4E66"
  quiet-dark: "#B6BAD0"
  late-light: "#A62F2B"
  late-dark: "#FF9C92"
  paper-light: "#F4F5F9"
  paper-dark: "#14151F"
  sheet-light: "rgba(255, 255, 255, 0.62)"
  sheet-dark: "rgba(25, 27, 40, 0.62)"
  row-light: "rgba(255, 255, 255, 0.95)"
  row-dark: "rgba(38, 41, 56, 0.95)"
  page-light: "rgba(255, 255, 255, 0.93)"
  page-dark: "rgba(27, 29, 42, 0.93)"
  well-light: "rgba(255, 255, 255, 0.55)"
  well-dark: "rgba(15, 17, 27, 0.55)"
  popup-light: "rgba(255, 255, 255, 0.55)"
  popup-dark: "rgba(31, 33, 48, 0.55)"
  dialog-light: "#FFFFFF"
  dialog-dark: "#1F2130"
  under-light: "rgba(255, 255, 255, 0.6)"
  under-dark: "rgba(31, 33, 48, 0.6)"
  line-light: "rgba(32, 35, 58, 0.08)"
  line-dark: "rgba(255, 255, 255, 0.08)"
typography:
  display:
    fontFamily: "SF Pro, system-ui"
    fontSize: "40pt"
    fontWeight: 700
    letterSpacing: "-0.6pt"
  headline:
    fontFamily: "SF Pro, system-ui"
    fontSize: "34pt"
    fontWeight: 700
    letterSpacing: "-0.5pt"
  dialog-title:
    fontFamily: "SF Pro, system-ui"
    fontSize: "21pt"
    fontWeight: 700
  title:
    fontFamily: "SF Pro, system-ui"
    fontSize: "17pt"
    fontWeight: 700
  subtitle:
    fontFamily: "SF Pro, system-ui"
    fontSize: "15pt"
    fontWeight: 400
  body:
    fontFamily: "SF Pro, system-ui"
    fontSize: "13pt"
    fontWeight: 400
  control:
    fontFamily: "SF Pro, system-ui"
    fontSize: "13pt"
    fontWeight: 500
  label:
    fontFamily: "SF Pro, system-ui"
    fontSize: "12pt"
    fontWeight: 400
  micro:
    fontFamily: "SF Pro, system-ui"
    fontSize: "11pt"
    fontWeight: 600
rounded:
  selection: "9pt"
  option: "10pt"
  row: "11pt"
  swatch-card: "14pt"
  field: "16pt"
  sheet: "18pt"
  side-panel: "22pt"
  search: "24pt"
  capsule: "999pt"
spacing:
  row-gap: "6pt"
  control-gap: "8pt"
  form-gap: "9pt"
  panel-inner: "10pt"
  panel: "14pt"
  section: "18pt"
  popup: "22pt"
  dialog: "24pt"
  page: "26pt"
components:
  button-main:
    backgroundColor: "{colors.accent-light}"
    textColor: "{colors.on-accent-light}"
    rounded: "{rounded.capsule}"
  button-glass:
    textColor: "{colors.ink-light}"
    typography: "{typography.control}"
    rounded: "{rounded.capsule}"
    padding: "0 14pt"
    height: "30pt"
  button-round:
    textColor: "{colors.ink-light}"
    rounded: "{rounded.capsule}"
    size: "36pt"
  dropdown:
    textColor: "{colors.ink-light}"
    typography: "{typography.control}"
    rounded: "{rounded.capsule}"
    padding: "0 14pt"
    height: "32pt"
  form-field:
    backgroundColor: "{colors.well-light}"
    textColor: "{colors.ink-light}"
    typography: "{typography.control}"
    rounded: "{rounded.field}"
    padding: "0 14pt"
    height: "32pt"
  segments:
    textColor: "{colors.ink-light}"
    rounded: "{rounded.capsule}"
    height: "34pt"
  sidebar-row-selected:
    backgroundColor: "{colors.accent-light}"
    textColor: "{colors.on-accent-light}"
    rounded: "{rounded.selection}"
  panel:
    backgroundColor: "{colors.sheet-light}"
    rounded: "{rounded.sheet}"
    padding: "14pt"
  work-row:
    backgroundColor: "{colors.row-light}"
    textColor: "{colors.ink-light}"
    rounded: "{rounded.row}"
    padding: "9pt 12pt"
  assignment-popup:
    backgroundColor: "{colors.popup-light}"
    textColor: "{colors.ink-light}"
    padding: "22pt"
    width: "360pt"
---

# Design System: CourseLoad Design B

**Scope.** This file covers Design B only: the second look of the native Apple apps, called "Liquid Glass" in Settings. Android's New style and the Windows app use its layout, palettes and measurements with Frost surfaces instead of glass. The website and Design A (Classic, on Android too) keep their own look. Nothing here is a reason to change them, and their palettes are not used here.

**Where it stands.** The Mac app is built, in `mac/Sources/CourseLoad/B/`. The iPhone and iPad apps are built, in `ios/App/B/`. Sizes and layouts below were measured on the Mac. Anything marked "Mac" is not a size to copy to a touch screen.

**Source of truth.** Colors: `Ink.swift` and `Look.swift`. Controls: `Glass.swift` and `When.swift`. Rows and panels: `mac/Sources/CourseLoad/B/Work/Pieces.swift`, `mac/Sources/CourseLoad/B/Work/WorkCard.swift` and `mac/Sources/CourseLoad/B/Settings/Parts.swift`. If this file and the code disagree, the code wins.

## Overview

**Creative North Star: "Soft Ink"**

Your classes are inks. Each class has one color, and where work piles up, the inks overlap. Behind everything, five large, blurred shapes drift slowly over pale cool paper, or near-black paper in the dark. The page you read sits on top on calm, nearly solid sheets.

There are two materials and each has one job. Apple's glass is for things you press and things that help you get around. Sheets are for things you read or write. The color comes from the background and the classes, so the interface itself can stay quiet.

It should feel modern, professional and calm, and like an app made for the device it's on. It rejects the plain blue productivity window, oversaturated color, flat buttons, dot matrix patterns, and a Mac window that looks like a stretched iPad app.

**Key Characteristics:**

- One ink per class, used for its ring, dots and page background.
- Real Liquid Glass on controls, with a hover you can see.
- Near-solid sheets behind text.
- Large, bold San Francisco titles with one plain sentence below.
- A background that drifts, answers the pointer, and rests when it should.
- Gentle color, with text that reads in every palette, light and dark.

## Colors

Pale, cool and gentle: soft poster inks behind dark blue-gray text, with one accent. Every token has a light and a dark value.

### Primary

- **Ink Indigo** (`accent-light`, `accent-dark`): the main button, the selected sidebar row, links, icons in lists, today, the "now" line, and focus and selection outlines. Words on it use `on-accent`. This is the default palette's accent; the chosen palette replaces it.

### Neutral

- **Ink** (`ink`): titles, body text and the words on glass controls. At 7 to 18% it also makes hover fills, grooves and field borders.
- **Quiet Ink** (`quiet`): second lines, hints, times and field names. It is the faintest text color.
- **Paper** (`paper`): the bottom layer, under the drifting shapes. The value listed is the afternoon one.
- **Sheet, Row and Page** (`sheet`, `row`, `page`): behind a group, behind one line in it, and behind long text you read or write.
- **Well** (`well`): inside a text field.
- **Popup and Dialog** (`popup`, `dialog`): the see-through tint of a pop-up, and the solid back of a dialog.
- **Under** (`under`): put behind quiet text that sits straight on glass.
- **Line** (`line`): the hairline around a sheet.

### Status

- **Late Red** (`late`): overdue work, failures and delete buttons. It is a text color, used on rows, sheets, pop-ups and dialogs. It isn't strong enough straight on the light background.

### Class inks

Ten starting colors for classes, from `ClassForm.swift`: `#B5603E`, `#6B7F3A`, `#C98E82`, `#2D6E6A`, `#C4952F`, `#85608F`, `#4F7088`, `#8A9A5B`, `#9C4A2F`, `#B39B72`. People can also pick their own.

- In the dark, a class color is lightened until it stands out from a row by at least 3 to 1 (`Ink.tint`).
- A class's page tints two of the five background shapes with its color. All five made each class feel like a different app.

### Palettes

Eleven are built in. Sunset, Dusk, Lagoon, Orchard and Smoke were made for the film gradients and have hand-picked film colors too. People can make more, and those are shared between their Apple devices.

| Palette | Accent, light | Accent, dark | Selected pill, dark | Five shapes |
|---|---|---|---|---|
| Soft ink (default) | `#4353C4` | `#9FACFF` | `#454B6C` | `#A9C6F7` `#F9B9AE` `#FBDD80` `#A0DCC0` `#C9B2F2` |
| Tide | `#1E6B85` | `#98BDCA` | `#444F5E` | `#8CC7E8` `#8FDCCF` `#B9D3F5` `#7FC4D6` `#C3E6D8` |
| Meadow | `#3C6E44` | `#A2BCA7` | `#464F55` | `#A9D8A0` `#F3E08E` `#8FD0B8` `#CFE39A` `#A8D5DE` |
| Ember | `#A54739` | `#D7ABA4` | `#544B54` | `#F7B39B` `#F6CF8B` `#EFA5AE` `#F9C3A4` `#D9B3DC` |
| Orchid | `#8A4594` | `#CCADD0` | `#514B60` | `#D8B0EC` `#F3AFCF` `#B7B8F4` `#EBBBE0` `#A9CBF3` |
| Slate | `#4B5D75` | `#B0B8C2` | `#4A4E5C` | `#C3CDD9` `#D5D3DC` `#B8C8D3` `#D9D8D3` `#C6CADB` |
| Sunset | `#B13D1B` | `#E0AB9B` | `#564B52` | `#F890C0` `#F7A25C` `#F0A0E4` `#FBC9BC` `#A9AAF0` |
| Dusk | `#5A3FAE` | `#BDB2DF` | `#4D4D63` | `#A58BE6` `#F79A8E` `#FBBB8C` `#E3B4DC` `#9CA6EC` |
| Lagoon | `#12666C` | `#97BCBE` | `#434F5B` | `#8CC4F2` `#8FE0B8` `#7ADCCB` `#BCE6D2` `#93B4EE` |
| Orchard | `#A13A26` | `#D8ACA4` | `#544B54` | `#F9B23C` `#F58E74` `#F6D98A` `#F2B79A` `#DB9CC4` |
| Smoke | `#4B5170` | `#B3B6C3` | `#4B4E5C` | `#C2C4CE` `#D4CFD8` `#B6BACA` `#DEDDDF` `#C9C6D2` |

The accents are what the code works out from each palette's own accent. The shapes are the starting colors. They change with the time of day: paler in the morning, rosier in the evening, bluer and quieter at night. In the dark, orange and yellow would turn brown, so they become wine and rose instead.

### Named Rules

**The Readable Everywhere Rule.** Text is at least 4.5 to 1 in every palette, light and dark, at every time of day and on every class's page. Colors that would break this are nudged until they pass. `mac/tools/ink-tests/run.sh` checks both text colors against the paper and shapes, the accents, and the selected pill, including odd palettes someone could make. It checks flat colors, not real glass, so also look at new glass on screen.

**The Gentle Color Rule.** Color is never oversaturated. Light shapes stop at 44% saturation and dark ones at 56%. The color picker limits strength too, to 0.085 for shapes and 0.125 for accents and classes (OKLCH chroma).

**The Ask the Palette Rule.** Views use `Ink.accent`, never a fixed accent color, because people change palettes. The same goes for every other color with a name here.

## Typography

**Display, Body and Label Font:** San Francisco (SF Pro), the Apple system font. The owner chose it for Design B, titles included.
**Mono Font:** SF Mono, only for code, logs, and editing a summary or guide as plain text.

**Character:** one family. Size and weight do the work, from very large bold titles down to quiet regular text. There is no second font for flavor.

### Hierarchy

Sizes are the Mac's.

- **Display** (bold, 40pt, tracking -0.6): the title of a main page, such as a week or a day. It stays on one line and may shrink to 60%.
- **Headline** (bold, 34pt, tracking -0.5): a lecture's title.
- **Dialog Title** (bold, 21pt): dialogs and pop-ups.
- **Title** (bold, 17pt): a panel's heading.
- **Subtitle** (regular, 15pt, `.title3`): the sentence under a page title.
- **Body** (regular, 13pt, `.body`): reading text. An item's name in a list is semibold.
- **Control** (medium, 13pt): words on buttons, dropdowns, fields and pills.
- **Label** (regular, 12pt, `.callout`): second lines, times and hints, usually in Quiet Ink.
- **Micro** (semibold, 11pt): cards in narrow week columns. This is the smallest reading size.

### Named Rules

**The System Styles Rule.** Where the code uses `.body`, `.callout` or `.title3`, keep the style and not the Mac's point size. The same styles are larger on iPhone and grow with the person's text size.

**The Steady Numbers Rule.** Times, percents, prices and counts use `monospacedDigit()`, so they line up and don't jiggle as they change.

**The One Sentence Rule.** The line under a page title says what matters in plain words, like "5 left to do, 40% of the way there."

## Layout

- **Window (Mac):** a glass sidebar (220pt, up to 300pt), a glass toolbar, and the page. The smallest window is 900 by 560pt.
- **Page edges (Mac):** 26pt on the sides, 24pt above the title, 22 to 26pt below. The toolbar's last button ends where the page ends.
- **Spacing:** 14pt between and inside panels, 10pt between a panel's title and its rows, 6pt between cards, 9pt between form rows, 18pt between the title and the page.
- **Week (Mac):** seven day columns plus Unplanned. When the page is narrower than 1080pt, the columns tighten and Unplanned becomes a tray along the bottom.
- **Day (Mac):** the timeline fills the space, with a 290pt column of work that needs a time.
- **Today (Mac):** a wide list beside a 320pt column. Below 780pt they stack.
- **Lecture (Mac):** any two of transcript, notes, summary, topics, explanations and files side by side (files can be on both), with a handle between them and the player below.
- **Beside the page (Mac):** an assignment can stay open in a side panel. It lies over the page if the page would drop below 640pt.
- **Settings (Mac):** its own window, with one column up to 720pt wide.

Each page decides from its own width, not the window's or the device's.

### Named Rules

**The Made for This Device Rule.** Mac layouts must not look like a stretched iPad app. The Mac uses its width, its toolbar, hover, right-click menus, keyboard shortcuts, tabs and windows. iPhone and iPad should use their own habits in the same way.

**The Level Edges Rule.** In a form, every row's control starts at the same left edge and fills the same width. Two controls sharing a row still end at the same right edge. Names sit in a fixed column on the left.

**The Soft Ends Rule.** Scrolling lists fade at an end only when more is hidden past it. The fade is 36pt deep, or 20pt in small lists. Scroll bars are hidden.

**iPhone and iPad.** The iPhone's layouts are listed in `docs/design-b.md`; its shared pieces are in `ios/App/B/Pieces.swift`. The iPad follows the Mac's layouts at touch sizes: rows at least 42pt high, 28pt page sides, and a long press wherever the Mac uses hover or a right-click. Hover, 30pt buttons and pointer effects are for the Mac.

## Elevation & Depth

Depth comes from material, not shadow. From back to front: paper, drifting shapes, sheet, row, glass control, pop-up, dialog. Sheets and rows have no shadow. Shadows are only for things that have left the page.

### Shadow Vocabulary

- **Glass thumb** (`0 2px 5px rgba(0, 0, 0, 0.14)`): the piece of glass on the current choice.
- **Held time** (`0 5px 10px rgba(0, 0, 0, 0.20)`): a time on the day while it's being moved.
- **Held card** (`0 9px 16px rgba(0, 0, 0, 0.22)`): an assignment being dragged. It also grows to 1.04 and turns solid so nothing shows through.
- **Search panel** (`0 14px 28px rgba(0, 0, 0, 0.20)`): the Command-K panel.

### The moving background

There are twenty-six to choose from in Settings (`Backdrop.swift`), and any of them goes with any palette:

- **Soft Shapes** (the usual one) and **Still**: five blurred shapes in the palette's pale colors. Each shape is blurred once and wanders on its own path over a minute or so, never in step with the others. Soft Shapes is the only one that answers you: the pointer only nudges shapes near it, slowly and each off to its own side, and a click eases them outward a little. The field never moves as one. A faint grain (2.2%) hides steps in dark gradients.
- **Film gradients**: Edge, Bend, Cove, Rise, Swell, Dunes, Drift, Flare and Veil. One or two huge blurred forms in strong color, with real black and film grain. They drift a few points a second and don't answer the pointer. Eight colors each (`Shade.film`): hand-picked for Sunset, Dusk, Lagoon, Orchard and Smoke, worked out for every other palette. The page's top left stays clear for the heading.
- **Glow**, **Prism** and **Map**: pale, in the palette's five colors, held to 4.5 to 1 under quiet text.
- **Seasonal**: Winter, String Lights, Village Lights, Midnight, Rose, Clover, Blossom, Summer Night, Moonlight and Harvest (`Sky.swift`). Two deep colors, two soft glows, and lights far out of focus. Each brings its own palette, and in the dark its sheets and rows take its deep color instead of gray. Nothing switches on by date. A switch hides them from the list, except the one in use.
- **Blank**: only the paper color. No sliders.
- **Your Own**: a photo or video from the device (`OwnPicture.swift`), kept there and never sent to the server. A video loses its sound when it's added, so it can't interrupt music or a recording, and it plays only while someone can see it. It starts sharp and 80% opaque, with sliders of its own for opacity, color and softness. It counts as a strong background, and titles get a calm patch behind them.

The film gradients and the last three are drawn by `ios/Glass/film.metal` (`Film.swift`), ten times a second: the color small, then stretched with the grain on top. Sliders set opacity, color, softness, grain and speed, separately for light and dark. In light mode, black turns to a soft tint as opacity drops, because half-there black is a muddy gray.

**Effects** (snow, fireworks, hearts, clovers, petals, bats, leaves) are a separate choice, None until picked, and run only on the home page. Things fall behind the cards, never over words, and rest on the cards' top edges. Snow lies where it could have fallen: deep in the open, a dusting under another card. Drifts are low and round, and nothing bounces. What's in the air fades out; it never freezes.

Finishing an assignment lets a drop of its class's ink spread and fade.

### Named Rules

**The Glass for Hands, Sheets for Eyes Rule.** Glass is for navigation and controls. Text you read or write sits on a sheet, row or page that is nearly solid.

**The No Glass on Glass Rule.** Glass can't bend other glass, and it smears under the pointer. A control on a larger piece of glass uses a quiet fill of Ink instead: 7% at rest, 12% under the pointer, 16% when open. The sidebar's semester menu, and arrows inside a glass pill, work this way.

**The Strong Background Rule.** Film gradients and the seasonal backgrounds are too strong for words. Over them sheets go from 62% to 80% solid, and glass pills and the player get a 55% backing (`Ink.veil`). The sidebar stays clear glass and its small text goes full strength instead (`Ink.side`). Protect the words this way, never by washing the background out.

**The Resting Background Rule.** The background stops when Reduce Motion is on, when its window isn't in front, or when it's covered. It only runs at full speed while it's answering someone.

**The See-Through Pop-Up Rule.** Assignment pop-ups are slightly see-through: a 55% tint over the system's glass. Large dialogs are solid.

### Motion

Movement is short and springy. Hover takes 0.12s. Lists, folds and drags use `.snappy` at 0.2 to 0.25s. Changing pages takes 0.32s: a new page rises 14pt, and the next week or day slides 46pt sideways. With Reduce Motion, pages only fade and progress rings don't slosh or pop.

Celebrations are ink too: drops and two thin rings from the circle for an exam or project (1.5s), and a wave for each class for a cleared week (3s). Each wave covers the one behind it, so class colors never mix to brown.

**Widgets** have no panels inside them. The background is washed pale and never gets darker (or lighter, in dark mode) than small red text can be read on, at 4.5 to 1. Heading, then rows the same height with equal gaps, ending on the bottom margin. Icons are 24pt in small and medium, 28pt where a row has the full width, and a to-do's box sits centered in the same space.

## Shapes

Everything is rounded, and an outer shape is rounder than what's inside it.

- **Capsules and circles:** every button, dropdown, date or time pill and row of choices.
- **Sheets** (18pt) hold **rows and cards** (11pt).
- **Fields** (16pt): round-ended at one line, and still tidy when they grow.
- **Choices in an open list, and times on the day** (10pt).
- **Selected sidebar row** (9pt).
- **Palette cards** (14pt), **side panel** (22pt), **search panel** (24pt).

Borders are thin: 1pt `line` around sheets, 1pt Ink at 18% around fields. A 2pt accent outline means selected, focused or today. Under the pointer, a row gets a 1pt accent outline at 45%.

Icons are SF Symbols.

## Components

### Page headers

The title, one line under it, and buttons on the right, lined up with the middle of the title (`VerticalAlignment.title`). 24pt to what's below. A class shows only its code, when and where it meets. The rest is behind the round info button.

### Files

A file is a row: a small square with its kind, its name, and a three-dot menu (`FileRow`). The way to add one is a quieter row of the same shape with a plus (`DropSlot`). Dropping works anywhere on the page, which outlines itself and says where the file will go. No dashed boxes.

### Buttons

A button under text or rows gets 14 to 16pt of space above it, and 10pt from the button beside it.


Real glass that answers you: it brightens under the pointer and gives a little when pressed.

- **Main button:** Apple's prominent glass in the accent, large capsule, with `on-accent` words. Use one per dialog or pop-up. When it's disabled or its window is behind another, the Mac grays it, so its words change to Quiet Ink (`MainLabel`).
- **Clear glass button:** every other button (`ClearGlass`). Ink words, no accent, at least 30pt tall. Hover adds 12% Ink.
- **Delete:** a clear glass button with Late Red words.
- **Round button:** one icon in a 36pt glass circle (`RoundGlass`), with a tooltip and a spoken name. The three-dot menu is the same shape. On a sheet it's a quiet 28pt circle (`QuietRound`).
- **All of a button works.** The circle or pill belongs inside the button's style. Drawn around the button, it looks right but only the icon takes clicks.
- **Disabled:** Quiet Ink words and no hover.

### Dropdowns, dates and times

- **Dropdown** (`GlassMenu`, `FormMenu`): a glass capsule with a small chevron. It opens a list with icons and a check on the current choice. Arrow keys and Return work. The option in hand has a 16% accent fill.
- **Date** (`DatePill`): a glass pill that says "Today, Dec 29" and opens a small month. The month is always six weeks, so its height never changes.
- **Time** (`TimePill`): a glass pill that opens a list of times with a field to type one.
- **Length** (`LengthPill`): minus, the length, plus, in one piece of glass.

### Rows of choices

`Segments` is a quiet groove, 34pt tall, with a piece of clear glass on the current choice. It's slightly taller than the groove. Press or drag and it lifts, magnifies the words below it and bends them at its edge. Arrow keys work. The tabs and the price table use the same glass thumb.

### Inputs

- **Field** (`FormField`): an inset well, not glass, because you write in it. Same height and text size as the dropdowns beside it.
- **Focus:** the border becomes 2pt accent.
- **Hint:** Quiet Ink at full strength, since Apple's own is too faint here. An example starts with "like": "like Organic Chemistry II". A hint that names the field doesn't: "Section".
- **Error:** one plain sentence in Late Red, inside the form, saying what to fix.
- **Form row** (`FormLine`): the name in Quiet Ink, then the control.
- **Day of the week** (`DayDot`): a 34pt glass circle, tinted and outlined when chosen.

### Panels and rows

- **Panel:** a sheet with a bold title and 14pt of padding. Rows go in it.
- **Assignment row** (`WideRow`): ring, name, class, then progress and when it's due at the right.
- **Settings row** (`SetRow`): what it is, a short reason, and its control at the right. At least 46pt tall.
- **Done work:** struck through, in Quiet Ink.

### Progress ring

The ring is on every assignment and is also its button. It starts empty. Starting work pours in about a third at once, so "just started" shows, and the class's ink rises to full with a check when done. Ink always fills upward from the bottom, never around the edge. Clicking moves it from not started to in progress to done.

### Ink dots

One dot per assignment, overlapping, in class colors, under each day of the week. Overlaps darken in light mode and brighten in the dark. Past seven, it shows six and a count.

### Navigation

- **Sidebar (Mac):** icons in the accent, and each class as a flat, pale square of its ink with a deep icon, reversed in the dark (`Shade.tile`; the icon is chosen in the class form or guessed from the name, and can have a color of its own, shown as picked), its code in bold and its name under it. An arrow opens a class into its parts. The selected row is filled with the accent.
- **Toolbar (Mac):** back and forward, the week or day with arrows in one piece of glass, then search, record and a main button to add an assignment. The week's name has a fixed width so the arrows stay put.
- **Search:** Command-K opens a glass panel that finds pages, classes, topics, lectures and notes.

### Pop-ups and dialogs

- **Pop-up:** opens beside what you clicked, with 22pt of padding. Assignments use 360pt.
- **Dialog:** solid, 24pt of padding, a bold title, and buttons at the bottom right with the main one last.

### Handwriting

Pages are written on iPad and read everywhere else. The writing is the point, so the page is nearly all paper.

- **Paper:** grid (the usual one), plain, lined or dotted, chosen per page. White, or near-black (11% white) in the dark. Lines are thin (0.75pt) system blue, not the palette's accent: 26pt apart, or 36pt for lined. Dotted paper is a choice for writing on, not decoration, so the rule against dot patterns doesn't cover it.
- **Pens:** Apple's own, with Apple's tool picker. Never a custom pen or toolbar. The fountain pen is the first one picked. The Pencil writes and fingers only move the page, which zooms from 50% to 400%.
- **Buttons:** pens, paper, full page and a three-dot menu, as 44pt glass circles at the right of the page's name. The pens button fills with the accent while they're out.
- **Room for the pens:** Apple's picker stays at the bottom, so a lecture's player moves up beside its title while the pens are out, and back down after.
- **With typed notes:** a lecture's typed and handwritten notes are one row in the list, with a Typed/Handwritten switch above the page. A page alone has the `pencil.and.scribble` icon and its first words.
- **To read:** everywhere else shows the page as a PDF on white paper, light or dark, with no pens or paper button.
- **Not synced yet** shows in Late Red beside the date, only while it's true.

### Asking Claude

Anything sent to Claude first shows the models to choose from, each with its estimated price for this text. The chosen one is marked. The button repeats it: "Summarize, about $0.04". Nothing is sent until that button is pressed.

## Do's and Don'ts

### Do:

- **Do** let titles and controls speak for themselves. Extra words are only for a problem and its fix, what a delete or replace loses, what something costs, and who can see it. One short sentence.
- **Do** use San Francisco everywhere, titles included.
- **Do** make every button, dropdown and pill real glass with a hover you can see (12% Ink on the Mac).
- **Do** put text you read or write on a sheet, row or page.
- **Do** keep text at 4.5 to 1 or better in every palette, light and dark, and run the ink tests after changing a color.
- **Do** line up form rows at equal width, 32pt tall, with names in a fixed column.
- **Do** start example hints with "like".
- **Do** fill progress rings upward.
- **Do** fade the ends of scrolling lists where more is hidden.
- **Do** show the model and price before anything goes to Claude, and repeat the price on the button.
- **Do** say how much is hidden when something is hidden, like a Sunday with work on it.
- **Do** use plain words in short sentences.

### Don't:

- **Don't** explain how a page works, why it's built that way, or which gestures to use.
- **Don't** change the website or Design A to match this file.
- **Don't** use flat buttons. A quiet fill is only for a control already on glass.
- **Don't** use Apple's stock date and time fields. Use the glass pills.
- **Don't** use oversaturated color or fixed accent colors.
- **Don't** use dot matrix patterns.
- **Don't** make a Mac layout that looks like a stretched iPad app.
- **Don't** make a second main button in the same dialog.
- **Don't** put Late Red text straight on the moving background.
- **Don't** let the background move with Reduce Motion on or in a window that isn't in front.
- **Don't** use emojis.
