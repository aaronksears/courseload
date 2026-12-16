from helpers import make_recording, transcribe, upload_part


def _two_part_recording(client):
    rec = make_recording(client)
    p1 = upload_part(client, rec["id"], duration=60)
    p2 = upload_part(client, rec["id"], duration=30)
    transcribe(client, p1["id"], [{"start": 1.5, "end": 4, "speaker": "SPEAKER_00", "text": "Hello"}], duration=60)
    transcribe(client, p2["id"], [{"start": 2, "end": 3, "speaker": "SPEAKER_01", "text": "Sorry, mic died"}], duration=30)
    client.patch(f"/api/recordings/{rec['id']}", json={"speaker_names": {"SPEAKER_00": "Professor"}})
    return rec


def test_text_export(client):
    rec = _two_part_recording(client)
    r = client.get(f"/api/recordings/{rec['id']}/transcript.txt")
    assert r.status_code == 200
    assert r.text.splitlines() == [
        "[0:01] Professor: Hello",
        "--- Recording resumed ---",
        "[1:02] Speaker 2: Sorry, mic died",
    ]


def test_srt_export(client):
    rec = _two_part_recording(client)
    srt = client.get(f"/api/recordings/{rec['id']}/transcript.srt").text
    assert srt.startswith("1\n00:00:01,500 --> 00:00:04,000\nProfessor: Hello\n")
    assert "2\n00:01:02,000 --> 00:01:03,000\nSpeaker 2: Sorry, mic died" in srt


def test_summary_missing_is_404(client):
    rec = make_recording(client)
    assert client.get(f"/api/recordings/{rec['id']}/summary.md").status_code == 404
