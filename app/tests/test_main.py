# Import FastAPI's in-process test client.
from fastapi.testclient import TestClient

# Import the application module so its startup hook can be patched in tests.
import main


# Verify the liveness endpoint works without opening a database connection.
def test_healthz_does_not_need_database(monkeypatch):
    # Prevent the lifespan startup hook from trying to create the database schema.
    monkeypatch.setattr(main, "ensure_schema", lambda: None)
    # Start the app lifespan and issue an in-process HTTP request.
    with TestClient(main.app) as client:
        resp = client.get("/healthz")
    # The liveness endpoint must respond successfully.
    assert resp.status_code == 200
    # Its response must report the healthy status.
    assert resp.json()["status"] == "ok"


# Verify request validation rejects an empty item name.
def test_create_item_rejects_empty_name(monkeypatch):
    # Prevent startup-time schema creation from requiring a database.
    monkeypatch.setattr(main, "ensure_schema", lambda: None)
    # Start the app lifespan and submit an invalid JSON body.
    with TestClient(main.app) as client:
        resp = client.post("/api/items", json={"name": ""})
    # Pydantic validation should reject the request with HTTP 422.
    assert resp.status_code == 422
