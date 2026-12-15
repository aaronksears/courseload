# Usage guide

[Back to the README](../README.md)

- [Classes and semesters](#classes-and-semesters)
- [Assignments](#assignments)
- [Sync Canvas and Learning Suite](#sync-canvas-and-learning-suite)
- [Import a spreadsheet](#import-a-spreadsheet)
- [Plan your week](#plan-your-week)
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

## Change the look

**Settings > Appearance** has color palettes, heading and body fonts, and backgrounds. To
make your own palette, pick one and click **Customize a copy**. These choices are saved
in your browser, so set them on each device you use.
