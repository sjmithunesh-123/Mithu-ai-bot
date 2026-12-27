"""Non-generative health checks for configured AI providers."""
from __future__ import annotations

import httpx

from config import get_image_config
from core import gemini
from image_ai.image_generator import GEMINI_IMAGE_MODEL


_GEMINI_MODELS_URL = "https://generativelanguage.googleapis.com/v1beta/models"
_FREE_TEXT_MODELS = frozenset(gemini.FREE_TEXT_MODELS)


def _http_status(url: str, headers: dict[str, str]) -> str:
    try:
        response = httpx.get(url, headers=headers, timeout=5.0)
    except (httpx.RequestError, ValueError):
        return "unreachable"
    if response.status_code in (401, 403):
        return "invalid_credentials"
    return "available" if response.is_success else "unavailable"


def _gemini_status() -> dict:
    key = gemini.api_key()
    if not key:
        return {
            "status": "not_configured",
            "free_text_models": [],
            "image_model_available": False,
        }
    try:
        response = httpx.get(
            _GEMINI_MODELS_URL,
            params={"pageSize": 100},
            headers={"x-goog-api-key": key},
            timeout=5.0,
        )
    except httpx.RequestError:
        return {
            "status": "unreachable",
            "free_text_models": [],
            "image_model_available": False,
        }
    if response.status_code in (401, 403):
        status = "invalid_credentials"
    elif not response.is_success:
        status = "unavailable"
    available: set[str] = set()
    if response.status_code not in (401, 403) and response.is_success:
        try:
            payload = response.json()
        except ValueError:
            payload = {}
        model_items = payload.get("models", []) if isinstance(payload, dict) else []
        if not isinstance(model_items, list):
            model_items = []
        supported = {}
        for item in model_items:
            if not isinstance(item, dict):
                continue
            methods = item.get("supportedGenerationMethods")
            supported[str(item.get("name", "")).removeprefix("models/")] = (
                {method for method in methods if isinstance(method, str)}
                if isinstance(methods, list)
                else set()
            )
        available = {
            name for name, methods in supported.items()
            if "generateContent" in methods
        }
        status = (
            "available"
            if available & _FREE_TEXT_MODELS
            else "free_models_unavailable"
        )
    return {
        "status": status,
        "free_text_models": sorted(available & _FREE_TEXT_MODELS),
        "image_model_available": GEMINI_IMAGE_MODEL in available,
    }


def provider_health() -> dict:
    """Probe the Gemini model catalog and the selected image provider only."""
    gemini_status = _gemini_status()
    image_config = get_image_config()
    provider = str(image_config.get("provider") or "").strip().lower()

    if provider == "gemini":
        image = {
            "provider": provider,
            "status": (
                "available_paid"
                if gemini_status["image_model_available"]
                else gemini_status["status"]
            ),
            "model": GEMINI_IMAGE_MODEL,
            "cost_tier": "paid",
        }
    elif provider in ("automatic1111", "local"):
        image = {
            "provider": provider,
            "status": _http_status(
                f"{str(image_config['automatic1111_url']).rstrip('/')}/sdapi/v1/options",
                {},
            ),
            "cost_tier": "local",
        }
    elif provider == "openai":
        key = str(image_config.get("openai_api_key") or "")
        image = {
            "provider": provider,
            "status": (
                _http_status(
                    f"{str(image_config['openai_base_url']).rstrip('/')}/models",
                    {"Authorization": f"Bearer {key}"},
                )
                if key else "not_configured"
            ),
            "cost_tier": "paid",
        }
    elif provider == "stability":
        key = str(image_config.get("stability_api_key") or "")
        image = {
            "provider": provider,
            "status": (
                _http_status(
                    "https://api.stability.ai/v1/user/account",
                    {"Authorization": f"Bearer {key}"},
                )
                if key else "not_configured"
            ),
            "cost_tier": "paid",
        }
    else:
        image = {"provider": provider or "unknown", "status": "unsupported"}

    return {
        "chat": {
            "provider": "gemini",
            "status": gemini_status["status"],
            "free_text_models": gemini_status["free_text_models"],
        },
        "image": image,
    }
