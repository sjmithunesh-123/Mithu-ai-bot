"""Real image generation through configurable Gemini, OpenAI or local providers."""
from __future__ import annotations

import base64
from io import BytesIO
import os
import re
import sys
import uuid
from pathlib import Path
from typing import Callable
from urllib.parse import urlsplit

import httpx
from PIL import Image, UnidentifiedImageError

from config import get_image_config
from image_ai.image_history import add as add_history, count_today


ASPECTS = {
    "1:1": (1024, 1024),
    "4:3": (1152, 864),
    "3:2": (1200, 800),
    "16:9": (1280, 720),
    "9:16": (720, 1280),
    "3:4": (864, 1152),
    "2:3": (800, 1200),
}
GEMINI_IMAGE_MODEL = "gemini-nano-banana-3"
MAX_IMAGE_BYTES = 20 * 1024 * 1024
MAX_IMAGE_PIXELS = 40_000_000


class ImageGenerationError(RuntimeError):
    pass


def _base_dir() -> Path:
    if getattr(sys, "frozen", False):
        return Path(sys.executable).parent
    return Path(__file__).resolve().parent.parent


def _output_dir(config: dict, owner_id: str | None = None) -> Path:
    configured = str(config.get("output_dir") or "").strip()
    directory = Path(configured).expanduser() if configured else _base_dir() / "generated_images"
    if owner_id is not None:
        try:
            owner_folder = uuid.UUID(owner_id).hex
        except (ValueError, AttributeError) as exc:
            raise ImageGenerationError("The image owner ID is invalid.") from exc
        directory = directory / "users" / owner_folder
    directory.mkdir(parents=True, exist_ok=True)
    return directory


def image_output_dir() -> Path:
    """Return the configured output directory used for generated images."""
    return _output_dir(get_image_config())


def _enhance_prompt(prompt: str, style: str) -> str:
    style = str(style or "").strip().lower()
    additions = {
        "realistic": "photorealistic, natural lighting, fine detail",
        "cinematic": "cinematic composition, dramatic lighting, movie still",
        "3d": "premium high-detail 3D render, polished materials",
        "cartoon": "colorful polished cartoon illustration",
        "artistic": "expressive artistic composition, cohesive style",
        "logo": "clean professional logo, vector-like, isolated, minimal background",
        "poster": "professional poster composition, clear visual hierarchy",
    }
    suffix = additions.get(style)
    return f"{prompt.strip()}. {suffix}" if suffix else prompt.strip()


def _save_bytes(directory: Path, content: bytes, suffix: str = "png") -> Path:
    path = directory / f"jarvis_{uuid.uuid4().hex}.{suffix}"
    path.write_bytes(content)
    return path


def _automatic1111_base_url(cfg: dict) -> str:
    url = str(cfg.get("automatic1111_url") or "").strip().rstrip("/")
    parsed = urlsplit(url)
    local_http = parsed.scheme == "http" and parsed.hostname in {
        "localhost",
        "127.0.0.1",
        "::1",
    }
    if (
        parsed.username
        or parsed.password
        or parsed.query
        or parsed.fragment
        or not parsed.hostname
        or not (parsed.scheme == "https" or local_http)
    ):
        raise ImageGenerationError(
            "Set AUTOMATIC1111_URL to a local HTTP endpoint or a trusted HTTPS endpoint."
        )
    return url


def _gemini_generate(prompt: str, width: int, height: int, cfg: dict) -> bytes:
    key = cfg.get("gemini_api_key", "")
    if not key:
        raise ImageGenerationError(
            "Gemini image generation is a paid provider. Configure GOOGLE_API_KEY to enable it."
        )
    from google import genai
    from google.genai import errors, types

    client = genai.Client(
        api_key=key,
        http_options=types.HttpOptions(timeout=180_000),
    )
    config = types.GenerateContentConfig(
        response_modalities=["TEXT", "IMAGE"],
        image_config=types.ImageConfig(
            aspect_ratio=_aspect_from_size(width, height),
            output_mime_type="image/png",
        ),
    )
    try:
        response = client.models.generate_content(
            model=GEMINI_IMAGE_MODEL,
            contents=prompt,
            config=config,
        )
    except errors.APIError as exc:
        status = getattr(exc, "code", None)
        if status == 429:
            detail = "Gemini image generation quota is unavailable. Check the paid API account."
        elif status in {401, 403}:
            detail = "Gemini rejected the image-generation credentials."
        else:
            detail = "Gemini image generation failed. Check the provider model and account."
        raise ImageGenerationError(detail) from exc
    for candidate in getattr(response, "candidates", []) or []:
        content = getattr(candidate, "content", None)
        for part in getattr(content, "parts", []) or []:
            inline_data = getattr(part, "inline_data", None)
            data = getattr(inline_data, "data", None)
            if isinstance(data, bytes) and data:
                return data
            if isinstance(data, str) and data:
                return base64.b64decode(data, validate=True)
    raise ImageGenerationError("Gemini returned no image data.")


def _openai_generate(prompt: str, width: int, height: int, cfg: dict) -> bytes:
    key = cfg.get("openai_api_key", "")
    if not key:
        raise ImageGenerationError(
            "OpenAI image generation is a paid provider. Configure OPENAI_API_KEY to enable it."
        )
    base = cfg["openai_base_url"].rstrip("/")
    size = _openai_size(width, height)
    response = httpx.post(
        f"{base}/images/generations",
        headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"},
        json={"model": cfg["openai_image_model"], "prompt": prompt, "size": size,
              "n": 1, "response_format": "b64_json"},
        timeout=180.0,
    )
    if response.status_code >= 400:
        raise ImageGenerationError(
            f"OpenAI rejected the image request (HTTP {response.status_code})."
        )
    data = response.json()
    item = (data.get("data") or [{}])[0]
    if item.get("b64_json"):
        return base64.b64decode(item["b64_json"])
    url = item.get("url")
    if url:
        downloaded = httpx.get(url, timeout=180.0)
        downloaded.raise_for_status()
        return downloaded.content
    raise ImageGenerationError("OpenAI-compatible provider returned no image.")


def _automatic1111_generate(prompt: str, width: int, height: int, cfg: dict) -> bytes:
    response = httpx.post(
        f"{_automatic1111_base_url(cfg)}/sdapi/v1/txt2img",
        json={"prompt": prompt, "width": width, "height": height, "steps": 24,
              "cfg_scale": 7.0, "sampler_name": "Euler a"},
        timeout=httpx.Timeout(300.0, connect=8.0),
    )
    if response.status_code >= 400:
        raise ImageGenerationError(
            f"Automatic1111 rejected the request (HTTP {response.status_code})."
        )
    images = response.json().get("images") or []
    if not images:
        raise ImageGenerationError("Automatic1111 returned no image.")
    return base64.b64decode(images[0].split(",", 1)[-1])


def interrupt_automatic1111(cfg: dict) -> None:
    try:
        response = httpx.post(
            f"{_automatic1111_base_url(cfg)}/sdapi/v1/interrupt",
            timeout=httpx.Timeout(8.0, connect=3.0),
        )
    except httpx.TimeoutException as exc:
        raise ImageGenerationError("Automatic1111 did not confirm the interrupt request.") from exc
    except httpx.RequestError as exc:
        raise ImageGenerationError("Automatic1111 could not be reached to interrupt generation.") from exc
    if response.status_code >= 400:
        raise ImageGenerationError(
            f"Automatic1111 rejected the interrupt request (HTTP {response.status_code})."
        )


def _stability_generate(prompt: str, width: int, height: int, cfg: dict) -> bytes:
    key = cfg["stability_api_key"]
    if not key:
        raise ImageGenerationError("Stability image generation needs STABILITY_API_KEY.")
    response = httpx.post(
        "https://api.stability.ai/v2beta/stable-image/generate/core",
        headers={"Authorization": f"Bearer {key}", "Accept": "image/*"},
        files={"none": (None, "")},
        data={"prompt": prompt, "output_format": "png", "aspect_ratio":
              _aspect_from_size(width, height)},
        timeout=300.0,
    )
    if response.status_code >= 400:
        raise ImageGenerationError(
            f"Stability rejected the request (HTTP {response.status_code})."
        )
    return response.content


def _aspect_from_size(width: int, height: int) -> str:
    ratio = width / max(1, height)
    closest = min(ASPECTS, key=lambda value: abs(
        ASPECTS[value][0] / ASPECTS[value][1] - ratio
    ))
    return closest


def _openai_size(width: int, height: int) -> str:
    if abs(width / max(1, height) - 1) < 0.05:
        return "1024x1024"
    if width > height:
        return "1536x1024"
    return "1024x1536"


def generate(
    prompt: str,
    *,
    style: str = "",
    aspect_ratio: str = "1:1",
    resolution: str = "standard",
    width: int = 0,
    height: int = 0,
    progress: Callable[[str], None] | None = None,
    owner_id: str | None = None,
    image_id: str = "",
    record_history: bool = True,
) -> dict:
    prompt = str(prompt or "").strip()
    if not prompt:
        raise ImageGenerationError("Image prompt is empty.")
    if aspect_ratio not in ASPECTS:
        raise ImageGenerationError("Choose a supported image aspect ratio.")
    if resolution not in {"standard", "high"}:
        raise ImageGenerationError("Choose a supported image resolution.")
    if image_id and not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", image_id):
        raise ImageGenerationError("The image ID is invalid.")
    if owner_id is not None and record_history:
        raise ImageGenerationError(
            "User-owned image generation cannot write to shared local history."
        )

    cfg = get_image_config()
    limit = max(1, int(cfg.get("daily_limit") or 20))
    if owner_id is None and count_today() >= limit:
        raise ImageGenerationError(
            f"The daily image generation limit of {limit} has been reached.")

    provider = str(cfg["provider"]).strip().lower()
    if resolution == "high" and provider not in {"automatic1111", "local"}:
        raise ImageGenerationError(
            "High resolution is supported only by the local Automatic1111 provider."
        )
    if width > 0 and height > 0:
        if width > 2048 or height > 2048:
            raise ImageGenerationError("Image dimensions cannot exceed 2048 pixels.")
    else:
        width, height = ASPECTS[aspect_ratio]
    if resolution == "high":
        scale = 2048 / max(width, height)
        width = round(width * scale)
        height = round(height * scale)
    enhanced = _enhance_prompt(prompt, style)

    if progress:
        progress("Preparing your image prompt")
    generators = {
        "gemini": _gemini_generate,
        "openai": _openai_generate,
        "stability": _stability_generate,
        "automatic1111": _automatic1111_generate,
        "local": _automatic1111_generate,
    }
    generator = generators.get(provider)
    if generator is None:
        raise ImageGenerationError(
            f"Unknown image provider '{provider}'. Use gemini, openai, stability, or automatic1111.")

    if progress:
        progress(f"Generating with {provider}")
    if provider in {"automatic1111", "local"}:
        _automatic1111_base_url(cfg)
    try:
        content = generator(enhanced, width, height, cfg)
    except httpx.TimeoutException as exc:
        raise ImageGenerationError(
            f"{provider} image generation timed out. Check the provider and try again."
        ) from exc
    except httpx.RequestError as exc:
        if provider in {"automatic1111", "local"}:
            detail = (
                "Automatic1111 is unreachable from the backend. Start it with its "
                "API enabled and set AUTOMATIC1111_URL to an endpoint reachable by "
                "the backend host."
            )
        else:
            detail = f"The configured {provider} image provider is unreachable."
        raise ImageGenerationError(detail) from exc
    if not content:
        raise ImageGenerationError("The image provider returned empty data.")
    if len(content) > MAX_IMAGE_BYTES:
        raise ImageGenerationError("The generated image exceeds the 20 MB storage limit.")

    output = _output_dir(cfg, owner_id)
    try:
        with Image.open(BytesIO(content)) as image:
            width, height = image.size
            if width < 1 or height < 1 or width * height > MAX_IMAGE_PIXELS:
                raise ImageGenerationError("The generated image dimensions are not supported.")
            image.verify()
        with Image.open(BytesIO(content)) as image:
            image.load()
            if image.mode not in {"RGB", "RGBA"}:
                image = image.convert("RGBA" if "A" in image.getbands() else "RGB")
            path = output / f"jarvis_{image_id or uuid.uuid4().hex}.png"
            image.save(path, format="PNG", optimize=True)
    except ImageGenerationError:
        raise
    except (UnidentifiedImageError, OSError, ValueError, Image.DecompressionBombError) as exc:
        raise ImageGenerationError(
            "The provider response was not a valid supported image."
        ) from exc
    if path.stat().st_size > MAX_IMAGE_BYTES:
        path.unlink(missing_ok=True)
        raise ImageGenerationError("The generated PNG exceeds the 20 MB storage limit.")

    model_name = {
        "gemini": GEMINI_IMAGE_MODEL,
        "openai": str(cfg.get("openai_image_model") or "gpt-image-1"),
        "stability": "stable-image-core",
        "automatic1111": str(cfg.get("automatic1111_model") or "Automatic1111"),
        "local": str(cfg.get("automatic1111_model") or "Automatic1111"),
    }[provider]
    if record_history:
        item = add_history(prompt, str(path), provider, width, height, style)
    else:
        from datetime import datetime, timezone

        item = {
            "id": image_id or uuid.uuid4().hex,
            "created_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "prompt": prompt[:4000],
            "path": str(path),
            "provider": provider,
            "model_name": model_name,
            "width": width,
            "height": height,
            "style": style,
            "aspect_ratio": aspect_ratio,
            "status": "completed",
        }
    if progress:
        progress("Image ready")
    return item


def regenerate(item_id: str = "", prompt: str = "", **kwargs) -> dict:
    if item_id:
        from image_ai.image_history import get
        item = get(item_id)
        if item:
            prompt = prompt or str(item.get("prompt") or "")
            kwargs.setdefault("style", item.get("style") or "")
            kwargs.setdefault("aspect_ratio",
                              _aspect_from_size(item.get("width") or 1024,
                                                item.get("height") or 1024))
    return generate(prompt, **kwargs)
