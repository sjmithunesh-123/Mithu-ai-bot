"""Analyze uploaded or captured images with a configurable vision model."""
from __future__ import annotations

from core import outcome


def analyze_image_action(parameters: dict, player=None, session_memory=None) -> str:
    path = str((parameters or {}).get("file_path") or "").strip()
    if not path:
        current = getattr(player, "current_file", None) if player else None
        path = str(current or "").strip()
    if not path:
        return "Please upload or attach an image first."

    action = str((parameters or {}).get("action") or "analyze").strip()
    question = str((parameters or {}).get("question") or "").strip()
    if player:
        player.set_state("ANALYZING_IMAGE")
    try:
        from image_ai.image_analyzer import analyze
        result = analyze(path, question=question, action=action)
        if player:
            player.show_image(path, "Image analysis")
            player.show_content("IMAGE ANALYSIS", result)
            player.set_state("HAPPY")
        return result
    except Exception as exc:
        if player:
            player.set_state("ERROR")
        return f"Image analysis failed: {exc}"


TOOL = {
    "name": "analyze_image",
    "tier": "core",
    "brief": "Describes an image, answers questions about it, or extracts visible text.",
    "description": (
        "Analyze an uploaded image. Use for image description, object and scene "
        "recognition, image question answering, and OCR."
    ),
    "parameters": {
        "type": "OBJECT",
        "properties": {
            "file_path": {"type": "STRING", "description": "Absolute image path; empty uses current upload."},
            "action": {"type": "STRING", "description": "analyze, describe, ocr or qa."},
            "question": {"type": "STRING", "description": "Question for qa mode."},
        },
    },
    "handler": analyze_image_action,
}
