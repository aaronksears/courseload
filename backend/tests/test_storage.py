import io
import zipfile

from helpers import make_recording, transcribe, upload_part


def _storage(client):
    return {row["term"]: row for row in client.get("/api/recordings/storage").json()}


def test_totals_by_term_including_no_class(client, new_class):
    c = new_class(client, term="Winter 2027")
    upload_part(client, make_recording(client, c["id"])["id"], pieces=(b"12345",))
    upload_part(client, make_recording(client, None, title="Group review")["id"], pieces=(b"123",))
    s = _storage(client)
    assert s["Winter 2027"]["bytes"] == 5 and s["Winter 2027"]["parts"] == 1
    assert s["No class"]["bytes"] == 3


def test_zip_contains_named_files(client, new_class):
    c = new_class(client, term="Spring 2027")
    rec = make_recording(client, c["id"], title="Genetics", date="2027-04-02")
    upload_part(client, rec["id"], pieces=(b"aa",))
    upload_part(client, rec["id"], pieces=(b"bb",))
    r = client.get("/api/recordings/storage/audio.zip?term=Spring 2027")
    assert r.status_code == 200
    names = sorted(zipfile.ZipFile(io.BytesIO(r.content)).namelist())
    assert names == ["Biology 210/2027-04-02 Genetics (part 1).m4a", "Biology 210/2027-04-02 Genetics (part 2).m4a"]


def test_delete_term_audio_keeps_transcripts(client, new_class):
    c = new_class(client, term="Summer 2027")
    rec = make_recording(client, c["id"])
    part = upload_part(client, rec["id"])
    transcribe(client, part["id"], [{"start": 0, "end": 1, "text": "kept text"}])
    r = client.delete("/api/recordings/storage/audio?term=Summer 2027")
    assert r.json()["deleted"] == 1
    assert client.get(f"/api/parts/{part['id']}/audio").status_code == 410
    full = client.get(f"/api/recordings/{rec['id']}").json()
    assert full["parts"][0]["lines"][0]["text"] == "kept text"
    assert _storage(client)["Summer 2027"]["bytes"] == 0
    assert client.post(f"/api/parts/{part['id']}/retry").status_code == 410
