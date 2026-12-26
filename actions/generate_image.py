"""Voice/text action: generate an original image and show it in the JARVIS HUD."""
from __future__ import annotations

import threading

from core import outcome


def generate_image_action(parameters: dict, player=None, session_memory=None) -> str:
    prompt = str((parameters or {}).get("prompt") or "").strip()
    if not prompt:
        return "Please describe the image you want me to create."

    style = str((parameters or {}).get("style") or "").strip()
    aspect_ratio = str((parameters or {}).get("aspect_ratio") or "1:1").strip()

    def _generate() -> str:
        try:
            if player:
                player.set_state("GENERATING_IMAGE")
            from image_ai.image_generator import generate

            def progress(text: str) -> None:
                if player:
                    player.write_log(f"IMAGE: {text}")

            item = generate(
                prompt,
                style=style,
                aspect_ratio=aspect_ratio,
                progress=progress,
            )
            path = item["path"]
            if player:
                player.show_image(path, "Generated image")
                player.set_state("HAPPY")
            return f"Your image is ready. Saved at: {path}"
        except Exception as exc:
            if player:
                player.set_state("ERROR")
                player.show_transcript("assistant",
                    "I couldn't generate that image. Check the image provider settings.")
            return f"Image generation failed: {exc}"

    # Put image generation off the Live/tool worker and keep the Qt UI thread-safe.
    threading.Thread(target=_generate, daemon=True, name="jarvis-image-generation").start()
    return "Sure — I'm generating your image now."


TOOL = {
    "name": "generate_image",
    "tier": "core",
    "brief": "Generates an original image from a text prompt and displays it on the HUD.",
    "description": (
        "Create, draw or generate an original image. Use for futuristic robots, "
        "wallpapers, posters, logos, characters, 3D art and product advertisements."
    ),
    "parameters": {
        "type": "OBJECT",
        "properties": {
            "prompt": {"type": "STRING", "description": "Detailed image prompt."},
            "style": {
                "type": "STRING",
                "description": "realistic, cinematic, 3d, cartoon, artistic, logo or poster.",
            },
            "aspect_ratio": {
                "type": "STRING",
                "description": "1:1, 4:3, 3:2, 16:9, 9:16, 3:4 or 2:3.",
            },
        },
        "required": ["prompt"],
    },
    "handler": generate_image_action,
}
