from fastapi.testclient import TestClient

import main


def test_healthz_does_not_need_database(monkeypatch):
    monkeypatch.setattr(main, "ensure_schema", lambda: None)
    with TestClient(main.app) as client:
        resp = client.get("/healthz")
    assert resp.status_code == 200
    assert resp.json()["status"] == "ok"


def test_create_item_rejects_empty_name(monkeypatch):
    monkeypatch.setattr(main, "ensure_schema", lambda: None)
    with TestClient(main.app) as client:
        resp = client.post("/api/items", json={"name": ""})
    assert resp.status_code == 422
