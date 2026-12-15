"""Spread review sessions over the days before a test, favoring the days with the least work."""
import datetime

Day = datetime.date


def candidate_days(start: Day, take: Day, today: Day, skip_weekdays: set[int]) -> list[Day]:
    """Days you could study: from start (never before today) up to the day before the test."""
    first = max(start, today)
    days = [first + datetime.timedelta(n) for n in range((take - first).days)]
    kept = [d for d in days if d.weekday() not in skip_weekdays]
    return kept or days  # if only skipped days are left, use them rather than nothing


def pick_dates(candidates: list[Day], n: int, load: dict[Day, int]) -> list[Day]:
    """Choose n days: the last one is always the day closest to the test (final review),
    the rest are spread evenly, taking the lightest day in each stretch."""
    if not candidates or n <= 0:
        return []
    n = min(n, len(candidates))
    last = candidates[-1]
    rest = candidates[:-1]
    k = n - 1
    picked = []
    for i in range(k):
        lo, hi = i * len(rest) // k, (i + 1) * len(rest) // k
        chunk = rest[lo:hi]
        center = (len(chunk) - 1) / 2
        picked.append(min(enumerate(chunk), key=lambda p: (load.get(p[1], 0), abs(p[0] - center)))[1])
    return picked + [last]


def session_titles(exam_title: str, n: int, topics: list[str]) -> list[str]:
    topics = [t.strip() for t in topics if t.strip()]
    titles = []
    for i in range(n - 1):
        label = topics[i] if i < len(topics) else f"Review {i + 1} of {n}"
        titles.append(f"{exam_title} · {label}")
    titles.append(f"{exam_title} · Final review / practice test")
    return titles
