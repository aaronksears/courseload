def test_terms_list_class_terms_and_save_dates(client, new_class):
    new_class(client, term="Winter 2027")
    assert client.get("/api/terms").json() == [{"name": "Winter 2027", "start_date": None, "end_date": None, "days_off": []}]
    r = client.put("/api/terms/Winter 2027", json={
        "start_date": "2027-01-06", "end_date": "2027-04-14",
        "days_off": [{"start": "2027-03-08", "end": "2027-03-12", "label": "Spring break"},
                     {"start": "2027-02-15", "label": "Presidents Day"}],
    })
    assert r.status_code == 200, r.text
    out = client.get("/api/terms").json()[0]
    assert out["start_date"] == "2027-01-06"
    assert [d["label"] for d in out["days_off"]] == ["Presidents Day", "Spring break"]
    assert out["days_off"][0]["end"] == "2027-02-15"


def test_term_dates_must_be_in_order(client):
    r = client.put("/api/terms/Fall 2027", json={"start_date": "2027-12-01", "end_date": "2027-09-01"})
    assert r.status_code == 422


def test_terms_are_private(client, other_client, new_class):
    new_class(client, term="Winter 2027")
    client.put("/api/terms/Winter 2027", json={"start_date": "2027-01-06", "end_date": "2027-04-14"})
    assert other_client.get("/api/terms").json() == []
