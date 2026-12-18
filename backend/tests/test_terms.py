def test_terms_list_class_terms_and_save_dates(client, new_class):
    new_class(client, term="Winter 2027")
    assert client.get("/api/terms").json() == [{
        "name": "Winter 2027", "start_date": None, "end_date": None, "finals_start": None, "finals_end": None,
        "days_off": [], "classes": 1, "archived": False}]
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


def _classes(client):
    return {c["name"]: c["term"] for c in client.get("/api/classes").json()}


def test_rename_term_moves_classes_and_dates(client, new_class):
    new_class(client, name="Chem", term="Winter 2072")
    new_class(client, name="Bio", term="Winter 2072")
    client.put("/api/terms/Winter 2072", json={"start_date": "2027-01-06", "end_date": "2027-04-14"})
    r = client.put("/api/terms/Winter 2072", json={"name": "  Winter   2027 "})
    assert r.status_code == 200, r.text
    assert r.json()["name"] == "Winter 2027" and r.json()["classes"] == 2
    assert _classes(client) == {"Chem": "Winter 2027", "Bio": "Winter 2027"}
    terms = client.get("/api/terms").json()
    assert [t["name"] for t in terms] == ["Winter 2027"]
    assert terms[0]["start_date"] == "2027-01-06"  # dates kept: only the name was sent


def test_rename_onto_existing_term_asks_then_merges(client, new_class):
    new_class(client, name="Chem", term="Wintr 2027")
    new_class(client, name="Bio", term="Winter 2027")
    client.put("/api/terms/Winter 2027", json={"start_date": "2027-01-06", "end_date": "2027-04-14"})
    client.put("/api/terms/Wintr 2027", json={"days_off": [{"start": "2027-02-15", "label": "Presidents Day"}]})
    r = client.put("/api/terms/Wintr 2027", json={"name": "Winter 2027"})
    assert r.status_code == 409 and r.json()["detail"]["code"] == "term_exists"
    assert _classes(client)["Chem"] == "Wintr 2027"  # nothing changed

    r = client.put("/api/terms/Wintr 2027", json={"name": "Winter 2027", "merge": True})
    assert r.status_code == 200, r.text
    assert _classes(client) == {"Chem": "Winter 2027", "Bio": "Winter 2027"}
    terms = client.get("/api/terms").json()
    assert len(terms) == 1 and terms[0]["classes"] == 2
    assert terms[0]["start_date"] == "2027-01-06"
    assert terms[0]["days_off"][0]["label"] == "Presidents Day"


def test_finals_week_and_partial_saves(client):
    r = client.put("/api/terms/Spring 2027", json={
        "start_date": "2027-01-06", "end_date": "2027-04-14", "finals_start": "2027-04-17",
        "days_off": [{"start": "2027-03-08", "end": "2027-03-12", "label": "Spring break"}]})
    assert r.status_code == 200, r.text
    assert r.json()["finals_end"] == "2027-04-17"  # one day when no end given
    r = client.put("/api/terms/Spring 2027", json={"finals_end": "2027-04-22"})
    out = r.json()
    assert (out["finals_start"], out["finals_end"]) == ("2027-04-17", "2027-04-22")
    assert out["days_off"][0]["label"] == "Spring break"  # not sent, so kept
    assert out["classes"] == 0
    assert client.put("/api/terms/Spring 2027", json={"finals_start": "2027-04-22", "finals_end": "2027-04-17"}).status_code == 422
    # Moving the last day before the saved first day is caught too.
    assert client.put("/api/terms/Spring 2027", json={"end_date": "2026-12-01"}).status_code == 422


def test_new_term_can_take_classes_and_be_deleted(client, new_class):
    chem = new_class(client, name="Chem", term="")
    new_class(client, name="Other", term="")
    r = client.put("/api/terms/Fall 2027", json={"class_ids": [chem["id"]], "start_date": "2027-08-25"})
    assert r.status_code == 200 and r.json()["classes"] == 1
    assert _classes(client) == {"Chem": "Fall 2027", "Other": ""}
    client.delete("/api/terms/Fall 2027")
    t = client.get("/api/terms").json()
    assert t[0]["name"] == "Fall 2027" and t[0]["start_date"] is None  # still on Chem, dates gone
    client.put("/api/terms/Empty 2030", json={})
    client.delete("/api/terms/Empty 2030")
    assert [x["name"] for x in client.get("/api/terms").json()] == ["Fall 2027"]


def test_rename_requires_a_name(client):
    client.put("/api/terms/Fall 2027", json={})
    assert client.put("/api/terms/Fall 2027", json={"name": "   "}).status_code == 400


def test_merge_from_the_editor_keeps_the_other_terms_dates(client, new_class):
    new_class(client, name="Chem", term="Wintr 2027")
    client.put("/api/terms/Winter 2027", json={"start_date": "2027-01-06", "end_date": "2027-04-14",
                                               "days_off": [{"start": "2027-02-15", "label": "Presidents Day"}]})
    # The editor sends every field, blank ones as null.
    r = client.put("/api/terms/Wintr 2027", json={"name": "Winter 2027", "merge": True, "start_date": None, "end_date": None,
                                                 "finals_start": "2027-04-17", "finals_end": None, "days_off": []})
    assert r.status_code == 200, r.text
    out = r.json()
    assert (out["start_date"], out["end_date"], out["finals_start"]) == ("2027-01-06", "2027-04-14", "2027-04-17")
    assert out["days_off"][0]["label"] == "Presidents Day" and out["classes"] == 1
