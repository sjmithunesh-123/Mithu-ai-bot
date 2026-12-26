"""Image understanding and OCR using a compatible vision model."""
from __future__ import annotations

import base64
from pathlib import Path

from core import gemini
from google.genai import types


def _mime_type(path: Path) -> str:
    suffix = path.suffix.lower()
    return {
        ".jpg": "image/jpeg",
        ".jpeg": "image/jpeg",
        ".png": "image/png",
        ".webp": "image/webp",
        ".gif": "image/gif",
        ".bmp": "image/bmp",
        ".tiff": "image/tiff",
    }.get(suffix, "application/octet-stream")


def analyze(path: str, question: str = "", action: str = "analyze") -> str:
    image_path = Path(path).expanduser()
    if not image_path.is_file():
        raise FileNotFoundError(f"Image not found: {path}")
    action = str(action or "analyze").lower().strip()
    instructions = {
        "describe": "Describe this image clearly, including the scene and important objects.",
        "analyze": "Analyze this image thoroughly: objects, scene, colors, composition, text, and likely context.",
        "ocr": "Extract all visible text exactly, preserving structure and line breaks. If no text is visible, say so.",
        "qa": "Answer the user's question about this image using only information visible in the image.",
    }
    prompt = str(question or "").strip() or instructions.get(action, instructions["analyze"])
    if action == "qa" and question:
        prompt = (
            "Answer this question about the attached image. "
            "Use only visible evidence and say when something is unclear.\n"
            f"QUESTION: {question}"
        )

    image_bytes = image_path.read_bytes()
    reply = gemini.call(
        [
            prompt,
            types.Part.from_bytes(data=image_bytes, mime_type=_mime_type(image_path)),
        ],
        tier=gemini.SMART,
        timeout_ms=60_000,
        vision=True,
    )
    if reply is None:
        return "I couldn't reach a vision model. Check the provider configuration and API key."
    try:
        text = reply.text.strip()
    except Exception:
        text = ""
    if not text:
        raise RuntimeError("The vision model returned an empty result.")
    return text
