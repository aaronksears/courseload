"""Date math for recurring assignments."""
import calendar
import datetime

MAX_OCCURRENCES = 150


def _add_months(d: datetime.date, months: int) -> datetime.date:
    m = d.month - 1 + months
    y = d.year + m // 12
    m = m % 12 + 1
    return datetime.date(y, m, min(d.day, calendar.monthrange(y, m)[1]))


def occurrence_dates(start: datetime.date, freq: str, until: datetime.date, weekdays: list[int] | None = None) -> list[datetime.date]:
    """Every due date from `start` through `until` (inclusive), capped at MAX_OCCURRENCES.

    weekly / biweekly use `weekdays` (0 = Monday); with none given they repeat on
    start's weekday. Biweekly counts weeks from the week `start` falls in.
    """
    if until < start:
        return [start]
    out: list[datetime.date] = []
    if freq == "daily":
        d = start
        while d <= until and len(out) < MAX_OCCURRENCES:
            out.append(d)
            d += datetime.timedelta(days=1)
    elif freq == "monthly":
        i = 0
        while len(out) < MAX_OCCURRENCES:
            d = _add_months(start, i)
            if d > until:
                break
            out.append(d)
            i += 1
    else:
        days = set(weekdays or [start.weekday()])
        step = 2 if freq == "biweekly" else 1
        week0 = start - datetime.timedelta(days=start.weekday())
        d = start
        while d <= until and len(out) < MAX_OCCURRENCES:
            week_index = (d - week0).days // 7
            if d.weekday() in days and week_index % step == 0:
                out.append(d)
            d += datetime.timedelta(days=1)
    return out or [start]


def numbered_title(title: str, n: int) -> str:
    """'Reading quiz {n}' becomes 'Reading quiz 3'. Titles without {n} stay the same."""
    return title.replace("{n}", str(n))
