"""Shared text AI engine for JARVIS side calls and mobile/backend clients."""
from __future__ import annotations

from dataclasses import dataclass
import os
from typing import Iterable

from core import gemini


class AIProviderUnavailable(RuntimeError):
    """No configured free-tier Gemini model returned a usable response."""


@dataclass(frozen=True)
class AICompletion:
    text: str
    model_name: str


class AIEngine:
    def __init__(self, default_provider: str | None = None) -> None:
        configured = (
            os.getenv("JARVIS_AI_PROVIDER", "gemini")
            if default_provider is None
            else default_provider
        )
        configured = str(configured or "").strip()
        self.default_provider = (
            "" if configured.lower() in ("gemini", "google", "google-gemini")
            else configured
        )

    def complete(
        self,
        message: str,
        history: Iterable[dict] | None = None,
        language: str = "",
        provider: str = "",
    ) -> AICompletion:
        messages = []
        for item in history or []:
            if not isinstance(item, dict):
                continue
            role = str(item.get("role") or "").strip()
            content = str(item.get("content") or "").strip()
            if role in ("user", "assistant") and content:
                messages.append(f"{role.upper()}: {content}")
        preferred_language = {"en": "English", "ta": "Tamil"}.get(
            str(language or "").strip().lower(),
            "the language already established in the conversation",
        )
        prompt = (
            "You are MITHU AI BOT, a helpful and natural conversational assistant. "
            "Use the conversation for follow-up context and do not invent facts.\n"
            "Automatically detect the latest user's language. Reply in the same "
            "language and script: English, Tamil, Tanglish (Tamil written in Latin "
            "letters), or the same English-Tamil mix. Match the user's casual or "
            "formal tone. Do not force a language preference when the message "
            "clearly uses another language. For a very short or ambiguous message, "
            f"prefer {preferred_language}.\n"
            "Explain technical and educational topics clearly, and answer casual "
            "conversation naturally.\n\n"
        )
        if messages:
            prompt += "CONVERSATION:\n" + "\n".join(messages[-16:]) + "\n\n"
        prompt += f"USER: {message}\nASSISTANT:"

        result = gemini.call(
            prompt,
            tier=gemini.FREE_TEXT,
            timeout_ms=60_000,
            provider=provider or self.default_provider,
            return_model=True,
        )
        if result is None:
            raise AIProviderUnavailable(
                "Gemini is unavailable, the API key was rejected, or the free-tier quota is exhausted."
            )
        reply, model_name = result
        response_text = getattr(reply, "text", None)
        if not isinstance(response_text, str) or not response_text.strip():
            raise AIProviderUnavailable("Gemini returned an empty response.")
        return AICompletion(response_text.strip(), str(model_name))

    def chat(
        self,
        message: str,
        history: Iterable[dict] | None = None,
        language: str = "",
        provider: str = "",
    ) -> str:
        try:
            return self.complete(message, history, language, provider).text
        except AIProviderUnavailable:
            return "I couldn't reach the AI service just now. Please try again."
