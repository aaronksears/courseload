def make_recording(client, class_id=None, title="Cell structure", date="2027-01-06", kind="lecture"):
    r = client.post("/api/recordings", json={"class_id": class_id, "title": title, "date": date, "kind": kind})
    assert r.status_code == 200, r.text
    return r.json()


def upload_part(client, recording_id, pieces=(b"abc", b"def"), name="memo.m4a", finish=True, duration=None):
    r = client.post(f"/api/recordings/{recording_id}/parts", json={"original_name": name, "content_type": "audio/mp4"})
    assert r.status_code == 200, r.text
    part = r.json()
    for i, piece in enumerate(pieces):
        r = client.put(f"/api/parts/{part['id']}/chunks/{i}", content=piece)
        assert r.status_code == 200, r.text
    if finish:
        r = client.post(f"/api/parts/{part['id']}/finish", json={"duration_sec": duration})
        assert r.status_code == 200, r.text
        part = r.json()
    return part


def transcribe(client, part_id, lines, duration=None):
    assert client.post(f"/api/parts/{part_id}/claim").status_code == 200
    r = client.post(f"/api/parts/{part_id}/transcript",
                    json={"lines": lines, "processing_sec": 12.5, "duration_sec": duration})
    assert r.status_code == 200, r.text
    return r.json()
