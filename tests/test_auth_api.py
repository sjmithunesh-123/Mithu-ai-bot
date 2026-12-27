from __future__ import annotations

from types import SimpleNamespace

from fastapi.testclient import TestClient

from backend import guest_api
from backend.api_server import app


def test_guest_chat_works_without_account_or_bearer_token(monkeypatch):
    monkeypatch.setattr(guest_api, "rate_limiter", guest_api.GuestRateLimiter())
    monkeypatch.setattr(
        guest_api.engine,
        "complete",
        lambda message, history, language: SimpleNamespace(
            text="வணக்கம்", model_name="test-model"
        ),
    )
    client = TestClient(app)
    response = client.post(
        "/v1/chat",
        json={"message": "வணக்கம்", "language": "ta", "history": []},
        headers={"X-Installation-ID": "123e4567-e89b-42d3-a456-426614174000"},
    )

    assert response.status_code == 200
    assert response.json()["response"] == "வணக்கம்"
    assert response.json()["conversation_id"]


def test_guest_voice_turn_works_without_backend_token(monkeypatch):
    monkeypatch.delenv("JARVIS_BACKEND_TOKEN", raising=False)
    monkeypatch.setattr(guest_api, "rate_limiter", guest_api.GuestRateLimiter())
    monkeypatch.setattr(
        guest_api.engine,
        "complete",
        lambda message, history, language: SimpleNamespace(
            text="Hello from voice", model_name="test-model"
        ),
    )

    response = TestClient(app).post(
        "/v1/voice/turn",
        json={"message": "Hello MITHU", "language": "en", "history": []},
        headers={"X-Installation-ID": "123e4567-e89b-42d3-a456-426614174003"},
    )

    assert response.status_code == 200
    assert response.json()["response"] == "Hello from voice"


def test_health_advertises_guest_and_database_free_mode():
    response = TestClient(app).get("/v1/health")

    assert response.status_code == 200
    assert response.json() == {
        "status": "ok",
        "guest_access": True,
        "database_required": False,
    }


def test_guest_rate_limit_and_installation_id_validation(monkeypatch):
    monkeypatch.setattr(guest_api, "rate_limiter", guest_api.GuestRateLimiter())
    monkeypatch.setattr(
        guest_api.engine,
        "complete",
        lambda *args: SimpleNamespace(text="ok", model_name="test-model"),
    )
    client = TestClient(app)
    headers = {"X-Installation-ID": "123e4567-e89b-42d3-a456-426614174001"}
    payload = {"message": "test"}

    for _ in range(20):
        assert client.post("/v1/chat", json=payload, headers=headers).status_code == 200
    limited = client.post("/v1/chat", json=payload, headers=headers)
    malformed = client.post(
        "/v1/chat",
        json=payload,
        headers={"X-Installation-ID": "not-a-uuid"},
    )

    assert limited.status_code == 429
    assert malformed.status_code == 400


def test_authentication_routes_are_not_part_of_guest_api():
    client = TestClient(app)

    assert client.get("/api/auth/me").status_code == 404
    assert client.post(
        "/api/auth/login",
        json={"email": "guest@example.test", "password": "not-used"},
    ).status_code == 404
