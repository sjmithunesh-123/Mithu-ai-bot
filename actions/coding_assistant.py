"""Bundled AI coding assistant action. Generated code is never executed."""
from __future__ import annotations


def coding_assistant_action(parameters: dict, player=None, session_memory=None) -> str:
    p = parameters or {}
    action = str(p.get("action") or "generate").lower().strip()
    description = str(p.get("description") or p.get("instruction") or "").strip()
    language = str(p.get("language") or "python").strip()
    code = str(p.get("code") or "").strip()
    file_path = str(p.get("file_path") or "").strip()
    output_path = str(p.get("output_path") or "").strip()
    if player:
        player.set_state("CODING")
    try:
        from coding_ai.code_assistant import (
            write_code, explain_code, debug_code, optimize_code,
        )
        if action in ("generate", "write"):
            result = write_code(description, language, output_path)
            text = str(result["code"])
            if result["path"]:
                text += f"\n\nSaved to: {result['path']}"
        elif action == "explain":
            text = explain_code(code=code, file_path=file_path)
        elif action == "debug":
            text = debug_code(description, code=code, file_path=file_path)
        elif action == "optimize":
            text = optimize_code(code=code, file_path=file_path, language=language)
        else:
            text = explain_code(code=code, file_path=file_path) if (code or file_path) \
                else write_code(description, language, output_path)["code"]
        if player:
            player.show_code_job({
                "title": "AI CODING",
                "status": "done",
                "detail": text[:4000],
            })
            player.set_state("HAPPY")
        return text
    except Exception as exc:
        if player:
            player.set_state("ERROR")
        return f"Coding assistance failed: {exc}"


TOOL = {
    "name": "coding_assistant",
    "tier": "core",
    "brief": "Generates, explains, debugs or optimizes code without executing it.",
    "description": (
        "Write or explain Python, HTML, CSS, JavaScript or another language; "
        "debug errors; optimize code; or save generated code to a file."
    ),
    "parameters": {
        "type": "OBJECT",
        "properties": {
            "action": {"type": "STRING", "description": "generate, explain, debug or optimize."},
            "description": {"type": "STRING", "description": "What code to generate or what error to debug."},
            "language": {"type": "STRING", "description": "Programming language."},
            "code": {"type": "STRING", "description": "Existing code to explain or optimize."},
            "file_path": {"type": "STRING", "description": "Existing source file path."},
            "output_path": {"type": "STRING", "description": "Where to save generated code."},
        },
        "required": ["action"],
    },
    "handler": coding_assistant_action,
}
