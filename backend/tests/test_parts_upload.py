from helpers import make_recording, upload_part


def test_pieces_are_joined_in_order(client):
    rec = make_recording(client)
    part = upload_part(client, rec["id"], pieces=(b"one-", b"two-", b"three"))
    assert part["status"] == "waiting" and part["size"] == 13
    assert client.get(f"/api/parts/{part['id']}/audio").content == b"one-two-three"


def test_resent_last_piece_is_not_duplicated(client):
    rec = make_recording(client)
    part = upload_part(client, rec["id"], pieces=(b"aaa", b"bbb"), finish=False)
    r = client.put(f"/api/parts/{part['id']}/chunks/1", content=b"bbb")
    assert r.status_code == 200 and r.json()["chunks_received"] == 2
    client.post(f"/api/parts/{part['id']}/finish", json={})
    assert client.get(f"/api/parts/{part['id']}/audio").content == b"aaabbb"


def test_skipped_piece_reports_expected(client):
    rec = make_recording(client)
    part = upload_part(client, rec["id"], pieces=(b"aaa",), finish=False)
    r = client.put(f"/api/parts/{part['id']}/chunks/3", content=b"zzz")
    assert r.status_code == 409 and r.json()["expected"] == 1 and r.json()["size"] == 3


def test_range_request(client):
    rec = make_recording(client)
    part = upload_part(client, rec["id"], pieces=(b"0123456789",))
    r = client.get(f"/api/parts/{part['id']}/audio", headers={"Range": "bytes=2-5"})
    assert r.status_code == 206
    assert r.content == b"2345"
    assert r.headers["content-range"] == "bytes 2-5/10"
    assert client.get(f"/api/parts/{part['id']}/audio", headers={"Range": "bytes=-3"}).content == b"789"


def test_unknown_file_type_rejected(client):
    rec = make_recording(client)
    r = client.post(f"/api/recordings/{rec['id']}/parts", json={"original_name": "virus.exe"})
    assert r.status_code == 400


def test_finish_without_audio_rejected(client):
    rec = make_recording(client)
    part = client.post(f"/api/recordings/{rec['id']}/parts", json={"original_name": "a.m4a"}).json()
    assert client.post(f"/api/parts/{part['id']}/finish", json={}).status_code == 400


def test_no_uploads_after_finish(client):
    rec = make_recording(client)
    part = upload_part(client, rec["id"])
    assert client.put(f"/api/parts/{part['id']}/chunks/2", content=b"x").status_code == 409


def test_download_has_attachment_name(client, new_class):
    rec = make_recording(client, new_class(client)["id"])
    part = upload_part(client, rec["id"])
    r = client.get(f"/api/parts/{part['id']}/audio?download=1")
    assert "attachment" in r.headers["content-disposition"]
    assert "Biology 210 2027-01-06 Cell structure.m4a" in r.headers["content-disposition"]
