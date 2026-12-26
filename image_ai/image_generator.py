"""Real image generation through configurable Gemini, OpenAI or local providers."""
from __future__ import annotations

import base64
import os
import sys
from pathlib import Path
from typing import Callable

import httpx
from PIL import Image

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


class ImageGenerationError(RuntimeError):
    pass


def _base_dir() -> Path:
    if getattr(sys, "frozen", False):
        return Path(sys.executable).parent
    return Path(__file__).resolve().parent.parent


def _output_dir(config: dict) -> Path:
    configured = str(config.get("output_dir") or "").strip()
    directory = Path(configured).expanduser() if configured else _base_dir() / "generated_images"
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
    import time
    path = directory / f"jarvis_{int(time.time() * 1000)}.{suffix}"
    path.write_bytes(content)
    return path


def _gemini_generate(prompt: str, width: int, height: int, cfg: dict) -> bytes:
    key = cfg["gemini_api_key"]
    if not key:
        raise ImageGenerationError(
            "Gemini image generation needs a Gemini API key or JARVIS_IMAGE_PROVIDER set.")
    from google import genai
    from google.genai import types

    client = genai.Client(api_key=key)
    config = types.GenerateImagesConfig(
        number_of_images=1,
        aspect_ratio=_aspect_from_size(width, height),
    )
    response = client.models.generate_images(
        model="imagen-4.0-generate-001",
        prompt=prompt,
        config=config,
    )
    for generated in getattr(response, "generated_images", []) or []:
        image = getattr(generated, "image", None)
        data = getattr(image, "image_bytes", None)
        if data:
            return bytes(data)
    raise ImageGenerationError("Gemini returned no image data.")


def _openai_generate(prompt: str, width: int, height: int, cfg: dict) -> bytes:
    key = cfg["openai_api_key"]
    if not key:
        raise ImageGenerationError("OpenAI image generation needs OPENAI_API_KEY.")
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
            f"Image provider returned HTTP {response.status_code}: {response.text[:300]}"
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
        f"{cfg['automatic1111_url'].rstrip('/')}/sdapi/v1/txt2img",
        json={"prompt": prompt, "width": width, "height": height, "steps": 24,
              "cfg_scale": 7.0, "sampler_name": "Euler a"},
        timeout=300.0,
    )
    if response.status_code >= 400:
        raise ImageGenerationError(
            f"Automatic1111 returned HTTP {response.status_code}: {response.text[:300]}"
        )
    images = response.json().get("images") or []
    if not images:
        raise ImageGenerationError("Automatic1111 returned no image.")
    return base64.b64decode(images[0].split(",", 1)[-1])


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
            f"Stability returned HTTP {response.status_code}: {response.text[:300]}"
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
    width: int = 0,
    height: int = 0,
    progress: Callable[[str], None] | None = None,
) -> dict:
    prompt = str(prompt or "").strip()
    if not prompt:
        raise ImageGenerationError("Image prompt is empty.")

    cfg = get_image_config()
    limit = max(1, int(cfg.get("daily_limit") or 20))
    if count_today() >= limit:
        raise ImageGenerationError(
            f"The daily image generation limit of {limit} has been reached.")

    if width > 0 and height > 0:
        width, height = min(width, 2048), min(height, 2048)
    else:
        width, height = ASPECTS.get(aspect_ratio, ASPECTS["1:1"])
    enhanced = _enhance_prompt(prompt, style)

    if progress:
        progress("Preparing your image prompt")
    provider = str(cfg["provider"]).lower()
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
    content = generator(enhanced, width, height, cfg)
    if not content:
        raise ImageGenerationError("The image provider returned empty data.")

    output = _output_dir(cfg)
    path = _save_bytes(output, content)
    try:
        with Image.open(path) as image:
            width, height = image.size
    except Exception:
        pass
    item = add_history(prompt, str(path), provider, width, height, style)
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
