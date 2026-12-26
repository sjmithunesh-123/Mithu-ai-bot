"""Conversation memory helpers shared by desktop and backend surfaces."""
from __future__ import annotations

from memory import conversation_history


class ConversationStore:
    def __init__(self, conversation_id: str | None = None) -> None:
        self.conversation_id = conversation_id or conversation_history.new_conversation_id()

    def history(self) -> list[dict]:
        conversation = conversation_history.get_conversation(self.conversation_id)
        if not conversation:
            return []
        return list(conversation.get("messages") or [])

    def append(self, role: str, content: str) -> None:
        conversation_history.append_message(self.conversation_id, role, content)

    def clear(self) -> bool:
        return conversation_history.delete_conversation(self.conversation_id)
