"""Design B's own palettes: kept per account, apart from design A's."""
from sqlalchemy import inspect, text

from app.database import engine, run_light_migrations

URL = "/api/preferences/glass-palettes"
SEA = {"id": "p1", "name": "Sea", "accent": "#2D6E8A", "shapes": ["#7FB3D5", "#A2D9CE", "#D6EAF8", "#76D7C4", "#AED6F1"]}


def test_saves_and_leaves_design_a_alone(client):
    old = client.get("/api/preferences/palettes").json()
    assert client.get(URL).json() == {"palettes": []}
    assert client.put(URL, json={"palettes": [SEA]}).json() == {"palettes": [SEA]}
    assert client.get(URL).json() == {"palettes": [SEA]}
    assert client.get("/api/preferences/palettes").json() == old


def test_private_to_each_person(client, other_client):
    client.put(URL, json={"palettes": [SEA]})
    assert other_client.get(URL).json() == {"palettes": []}


def test_refuses_what_the_apps_could_not_draw(client):
    for bad in ({"accent": "blue"}, {"shapes": SEA["shapes"][:4]}, {"shapes": ["#12345"] * 5}, {"name": "  "}):
        assert client.put(URL, json={"palettes": [{**SEA, **bad}]}).status_code == 422
    assert client.put(URL, json={"palettes": [SEA] * 51}).status_code == 422
    assert client.get(URL).json() == {"palettes": []}


def test_a_database_from_before_gets_the_column():
    with engine.begin() as c:
        c.execute(text("ALTER TABLE users DROP COLUMN glass_palettes"))
    engine.dispose()
    run_light_migrations()
    assert "glass_palettes" in {c["name"] for c in inspect(engine).get_columns("users")}
