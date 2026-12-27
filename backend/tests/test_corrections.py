"""Fixing typos in a transcript."""
import sqlalchemy as sa

from app import corrections, models
from helpers import make_recording, transcribe, upload_part


def lecture(client, *texts):
    rec = make_recording(client)
    part = upload_part(client, rec["id"], duration=100)
    transcribe(client, part["id"], [{"start": i * 5, "end": i * 5 + 4, "speaker": "SPEAKER_00", "text": t}
                                    for i, t in enumerate(texts)], duration=100)
    return client.get(f"/api/recordings/{rec['id']}").json()


def lines(rec):
    return [l for p in rec["parts"] for l in p["lines"]]


def fix(client, rec, i, text, was=None):
    l = lines(rec)[i]
    return client.patch(f"/api/recordings/{rec['id']}/lines/{l['id']}", json={"was": was or l["text"], "text": text})


def test_what_changed():
    w = corrections.changed_words
    assert w("Then mitosus begins.", "Then mitosis begins.") == ("mitosus", "mitosis")
    assert w("It ends in mitosus.", "It ends in mitosis!") == ("mitosus", "mitosis")
    assert w("the end of plasmic reticulum", "the endoplasmic reticulum") == ("end of plasmic", "endoplasmic")
    assert w("so krebs cycle", "so Krebs cycle") == ("krebs", "Krebs")
    assert w("a cell", "the cell") is None          # too short to look for
    assert w("the cell", "the big cell") is None    # only added
    assert w("the big cell", "the cell") is None    # only removed
    assert w("Wait, what", "Wait what") is None     # only punctuation
    assert w("one two three four five six seven", "a b c d e f g") is None


def test_fix_one_line_then_the_rest(client):
    rec = lecture(client, "First, mitosus begins.", "Mitosus has phases, and mitosus ends.", "Mitosuses are not it.", "Bye.")
    r = fix(client, rec, 0, "  First,  mitosis\nbegins. ").json()
    got = lines(r["recording"])
    assert got[0]["text"] == "First, mitosis begins." and got[0]["original"] == "First, mitosus begins."
    assert got[1]["original"] is None
    assert r["again"] == {"find": "mitosus", "replace": "mitosis", "lines": 1}
    r = client.post(f"/api/recordings/{rec['id']}/lines/replace", json={"find": "mitosus", "replace": "mitosis"}).json()
    assert r["changed"] == 1
    assert [l["text"] for l in lines(r["recording"])] == [
        "First, mitosis begins.", "Mitosis has phases, and mitosis ends.", "Mitosuses are not it.", "Bye."]

    # Search, the download and the word count follow.
    assert client.get("/api/search?q=mitosis").json()["lectures"][0]["recording_id"] == rec["id"]
    left = client.get("/api/search?q=mitosus").json()["lectures"]
    assert [h["line_id"] for h in left] == [lines(rec)[2]["id"]]  # only "Mitosuses", which wasn't changed
    assert "mitosus" not in client.get(f"/api/recordings/{rec['id']}/transcript.txt").text
    assert fix(client, r["recording"], 3, "Good bye all.").json()["recording"]["parts"][0]["words"] == 3 + 6 + 4 + 3


def test_put_back_the_original(client):
    rec = lecture(client, "Then mitosus.", "More mitosus.")
    rec = fix(client, rec, 0, "Then mitosis.").json()["recording"]
    rec = fix(client, rec, 0, "Then meiosis.").json()["recording"]
    assert lines(rec)[0]["original"] == "Then mitosus."  # the machine's words, not the last edit
    r = fix(client, rec, 0, "Then mitosus.").json()
    assert lines(r["recording"])[0]["original"] is None and r["again"] is None


def test_what_is_refused(client, other_client):
    rec = lecture(client, "Then mitosus.")
    assert fix(client, rec, 0, "   ").status_code == 400
    assert fix(client, rec, 0, "Mine", was="Something else").status_code == 409
    assert fix(other_client, rec, 0, "Mine").status_code == 404
    url = f"/api/recordings/{rec['id']}/lines/replace"
    assert other_client.post(url, json={"find": "then", "replace": "x"}).status_code == 404
    assert client.post(url, json={"find": " ", "replace": "x"}).status_code == 400
    assert client.post(url, json={"find": "th.n", "replace": r"\1"}).json()["changed"] == 0  # not a pattern
    # Another lecture's line can't be reached through this one.
    other = lecture(client, "Elsewhere")
    assert client.patch(f"/api/recordings/{rec['id']}/lines/{lines(other)[0]['id']}",
                        json={"was": "Elsewhere", "text": "No"}).status_code == 409
    # While it's being transcribed again, there's nothing to correct.
    client.post(f"/api/parts/{rec['parts'][0]['id']}/retry")
    assert fix(client, rec, 0, "Then mitosis.").status_code == 409


def test_older_database_gets_the_column(tmp_path, monkeypatch):
    from app import database
    old = sa.create_engine(f"sqlite:///{tmp_path}/old.db")
    models.Base.metadata.create_all(old)
    with old.begin() as c:
        c.execute(sa.text("ALTER TABLE transcript_lines DROP COLUMN original"))
    monkeypatch.setattr(database, "engine", old)
    database.run_light_migrations()
    database.run_light_migrations()
    assert "original" in {c["name"] for c in sa.inspect(old).get_columns("transcript_lines")}
