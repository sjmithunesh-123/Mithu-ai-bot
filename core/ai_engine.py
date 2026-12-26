"""Shared text AI engine for JARVIS side calls and mobile/backend clients."""
from __future__ import annotations

from typing import Iterable

from core import gemini


class AIEngine:
    def __init__(self, default_provider: str = "") -> None:
        self.default_provider = str(default_provider or "").strip()

    def chat(
        self,
        message: str,
        history: Iterable[dict] | None = None,
        language: str = "",
        provider: str = "",
    ) -> str:
        messages = []
        for item in history or []:
            if not isinstance(item, dict):
                continue
            role = str(item.get("role") or "").strip()
            content = str(item.get("content") or "").strip()
            if role in ("user", "assistant") and content:
                messages.append(f"{role.upper()}: {content}")
        language_rule = (
            f"Reply naturally in {language}."
            if language else
            "Reply in the user's language. English and Tamil are both supported."
        )
        prompt = (
            "You are JARVIS, a helpful personal AI robot assistant.\n"
            "Use the conversation for follow-up context. Do not invent facts.\n"
            f"{language_rule}\n\n"
        )
        if messages:
            prompt += "CONVERSATION:\n" + "\n".join(messages[-16:]) + "\n\n"
        prompt += f"USER: {message}\nASSISTANT:"

        reply = gemini.call(
            prompt,
            tier=gemini.SMART,
            timeout_ms=60_000,
            provider=provider or self.default_provider,
        )
        if reply is None:
            return "I couldn't reach the AI service just now. Please try again."
        try:
            text = reply.text.strip()
        except Exception:
            text = ""
        return text or "I couldn't produce a response right now."
