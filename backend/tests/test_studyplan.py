"""Run from backend/: python -m pytest tests"""
import datetime as dt

from app.studyplan import candidate_days, pick_dates, session_titles

D = dt.date


def test_sessions_end_the_day_before_the_test_and_skip_sunday():
    days = candidate_days(D(2026, 12, 16), D(2026, 12, 24), D(2026, 12, 15), {6})
    assert days[0] == D(2026, 12, 16)
    assert days[-1] == D(2026, 12, 23)
    assert D(2026, 12, 20) not in days  # a Sunday
    assert D(2026, 12, 24) not in days


def test_never_plans_in_the_past():
    days = candidate_days(D(2026, 12, 1), D(2026, 12, 20), D(2026, 12, 18), set())
    assert days == [D(2026, 12, 18), D(2026, 12, 19)]


def test_prefers_light_days_and_keeps_final_review_last():
    days = [D(2026, 12, d) for d in (16, 17, 18, 19, 21, 22, 23)]
    load = {D(2026, 12, 17): 2, D(2026, 12, 21): 1}
    picked = pick_dates(days, 4, load)
    assert picked[-1] == D(2026, 12, 23)
    assert D(2026, 12, 17) not in picked and D(2026, 12, 21) not in picked
    assert picked == sorted(picked) and len(set(picked)) == 4


def test_more_sessions_than_days_uses_every_day():
    days = [D(2026, 12, 22), D(2026, 12, 23)]
    assert pick_dates(days, 5, {}) == days


def test_titles_use_topics_then_numbers():
    assert session_titles("Midterm", 3, ["Ch. 4", ""]) == [
        "Midterm · Ch. 4", "Midterm · Review 2 of 3", "Midterm · Final review / practice test",
    ]
