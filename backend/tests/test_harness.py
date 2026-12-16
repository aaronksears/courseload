def test_login_works(client):
    r = client.get("/api/classes")
    assert r.status_code == 200
    assert r.json() == []


def test_users_are_separate(client, other_client, new_class):
    new_class(client)
    assert len(client.get("/api/classes").json()) == 1
    assert other_client.get("/api/classes").json() == []
