from __future__ import annotations

import base64
from pathlib import Path
from types import SimpleNamespace

from fastapi.testclient import TestClient

from backend import guest_api
from backend.api_server import app


INSTALLATION_ID = "123e4567-e89b-42d3-a456-426614174002"


def test_guest_file_analysis_is_stateless_and_accepts_plain_text(monkeypatch):
    monkeypatch.setattr(guest_api, "rate_limiter", guest_api.GuestRateLimiter())
    calls = []

    def complete(message, history, language):
        calls.append((message, history, language))
        return SimpleNamespace(text="File summary", model_name="test-model")

    monkeypatch.setattr(guest_api.engine, "complete", complete)
    response = TestClient(app).post(
        "/v1/files/analyze",
        headers={"X-Installation-ID": INSTALLATION_ID},
        data={"question": "Summarize this", "language": "en"},
        files={"file": ("notes.txt", b"important local notes", "text/plain")},
    )

    assert response.status_code == 200
    assert response.json()["result"] == "File summary"
    assert "important local notes" in calls[0][0]
    assert calls[0][1] == []


def test_file_upload_limit_is_enforced(monkeypatch):
    monkeypatch.setattr(guest_api, "MAX_UPLOAD_BYTES", 3)
    monkeypatch.setattr(guest_api, "rate_limiter", guest_api.GuestRateLimiter())
    response = TestClient(app).post(
        "/v1/files/analyze",
        headers={"X-Installation-ID": INSTALLATION_ID},
        files={"file": ("notes.txt", b"four", "text/plain")},
    )

    assert response.status_code == 413


def test_guest_image_generation_blocks_paid_provider(monkeypatch):
    monkeypatch.setattr(guest_api, "rate_limiter", guest_api.GuestRateLimiter())
    import config

    monkeypatch.setattr(
        config,
        "get_image_config",
        lambda: {"provider": "openai", "automatic1111_url": ""},
    )
    response = TestClient(app).post(
        "/v1/image/generate",
        headers={"X-Installation-ID": INSTALLATION_ID},
        json={"prompt": "a blue robot", "image_id": "image-1"},
    )

    assert response.status_code == 503
    assert "local Automatic1111" in response.json()["detail"]


def test_guest_image_generation_returns_bytes_and_cleans_server_file(
    monkeypatch, tmp_path: Path
):
    monkeypatch.setattr(guest_api, "rate_limiter", guest_api.GuestRateLimiter())
    import config
    import image_ai.image_generator

    monkeypatch.setattr(
        config,
        "get_image_config",
        lambda: {
            "provider": "automatic1111",
            "automatic1111_url": "http://127.0.0.1:7860",
        },
    )
    generated_file = tmp_path / "generated.png"
    generated_file.write_bytes(b"png-bytes")

    def generate(*args, **kwargs):
        return {
            "id": kwargs["image_id"],
            "path": str(generated_file),
            "provider": "automatic1111",
            "model_name": "local",
            "created_at": "2026-01-01T00:00:00+00:00",
            "width": 512,
            "height": 512,
        }

    monkeypatch.setattr(image_ai.image_generator, "generate", generate)
    response = TestClient(app).post(
        "/v1/image/generate",
        headers={"X-Installation-ID": INSTALLATION_ID},
        json={"prompt": "a blue robot", "image_id": "image-1"},
    )

    assert response.status_code == 200
    assert base64.b64decode(response.json()["image_base64"]) == b"png-bytes"
    assert not generated_file.exists()


def test_guest_upload_rate_limit_runs_before_body_is_parsed(monkeypatch):
    limiter = guest_api.GuestRateLimiter()
    monkeypatch.setattr(guest_api, "rate_limiter", limiter)
    client = TestClient(app)
    headers = {"X-Installation-ID": INSTALLATION_ID}
    payload = {"file": ("notes.txt", b"data", "text/plain")}

    for _ in range(6):
        response = client.post(
            "/v1/files/analyze",
            headers=headers,
            files=payload,
        )
        assert response.status_code != 429
    limited = client.post(
        "/v1/files/analyze",
        headers=headers,
        files=payload,
    )

    assert limited.status_code == 429
