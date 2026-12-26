from __future__ import annotations

from pathlib import Path

from core import gemini
from config import get_ai_provider


def _ask(prompt: str) -> str:
    provider = get_ai_provider()
    reply = gemini.call(
        prompt,
        tier=gemini.SMART,
        timeout_ms=90_000,
        provider=provider,
    )
    if reply is None:
        raise RuntimeError("No AI coding provider answered the request.")
    try:
        return reply.text.strip()
    except Exception:
        raise RuntimeError("The AI coding provider returned an empty result.")


def write_code(description: str, language: str = "python", output_path: str = "") -> dict:
    language = str(language or "python").strip() or "python"
    prompt = (
        f"Generate complete, working {language} code for this request:\n"
        f"{description}\n\n"
        "Return only code unless a short filename or run instruction is essential. "
        "Never add unsafe shell commands or execute code."
    )
    code = _ask(prompt)
    result = {"language": language, "code": code, "path": ""}
    if output_path:
        path = Path(output_path).expanduser()
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(code, encoding="utf-8")
        result["path"] = str(path)
    return result


def explain_code(code: str = "", file_path: str = "") -> str:
    source = code
    if not source and file_path:
        path = Path(file_path).expanduser()
        if not path.is_file():
            raise FileNotFoundError(f"Code file not found: {file_path}")
        source = path.read_text(encoding="utf-8", errors="replace")
    if not source:
        raise ValueError("No code or code file was supplied.")
    return _ask(
        "Explain this code in clear steps, including purpose, inputs, outputs, "
        "important functions, risks, and suggested improvements:\n\n" + source[:50000]
    )


def debug_code(error: str, code: str = "", file_path: str = "") -> str:
    source = code
    if not source and file_path:
        source = Path(file_path).expanduser().read_text(encoding="utf-8", errors="replace")
    return _ask(
        "Diagnose this code and error. Explain likely causes, show a concrete fix, "
        "and do not execute any code.\n\nERROR:\n"
        f"{error[:20000]}\n\nCODE:\n{source[:50000]}"
    )


def optimize_code(code: str = "", file_path: str = "", language: str = "") -> str:
    source = code
    if not source and file_path:
        source = Path(file_path).expanduser().read_text(encoding="utf-8", errors="replace")
    if not source:
        raise ValueError("No code or code file was supplied.")
    return _ask(
        f"Optimize this {language or 'code'} for correctness, clarity, performance, "
        "and maintainability. Provide the improved complete code and a short change summary.\n\n"
        + source[:50000]
    )
