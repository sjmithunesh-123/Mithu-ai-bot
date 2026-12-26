"""Local conversation transcript storage for the desktop history view."""
from __future__ import annotations

import json
import os
import threading
import uuid
from datetime import datetime
from pathlib import Path
import sys

from memory.file_lock import file_lock

BASE_DIR = Path(sys.executable).parent if getattr(sys, "frozen", False) else Path(__file__).resolve().parent.parent
HISTORY_PATH = BASE_DIR / "memory" / "conversations.json"
SESSION_LIMIT = 100
_lock = threading.RLock()


def new_conversation_id() -> str:
    return uuid.uuid4().hex


def _read() -> dict:
    if not HISTORY_PATH.exists():
        return {"version": 1, "conversations": []}
    data = json.loads(HISTORY_PATH.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or not isinstance(data.get("conversations"), list):
        raise ValueError("Conversation history file has an invalid format.")
    if any(
        not isinstance(item, dict)
        or not isinstance(item.get("id"), str)
        or not isinstance(item.get("messages"), list)
        or any(not isinstance(message, dict) for message in item["messages"])
        for item in data["conversations"]
    ):
        raise ValueError("Conversation history contains an invalid entry.")
    return data


def _write(data: dict) -> None:
    HISTORY_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp = HISTORY_PATH.with_name(HISTORY_PATH.name + ".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(tmp, HISTORY_PATH)


def append_message(conversation_id: str, role: str, content: str) -> None:
    """Append one completed transcript message and retain the newest 100 sessions."""
    role = str(role or "").strip().lower()
    content = str(content or "").strip()
    if role not in {"user", "assistant"}:
        raise ValueError("Conversation role must be 'user' or 'assistant'.")
    if not conversation_id or not content:
        return

    now = datetime.now().astimezone().isoformat(timespec="microseconds")
    with _lock, file_lock(HISTORY_PATH):
        data = _read()
        conversations = data["conversations"]
        session = next((item for item in conversations
                        if item.get("id") == conversation_id), None)
        if session is None:
            session = {
                "id": conversation_id,
                "created_at": now,
                "updated_at": now,
                "title": "New conversation",
                "messages": [],
            }
            conversations.append(session)
        session["updated_at"] = now
        session["messages"].append({
            "role": role,
            "content": content,
            "created_at": now,
        })
        if role == "user" and session.get("title", "New conversation") == "New conversation":
            session["title"] = content[:96].replace("\n", " ").strip() or "New conversation"
        data["conversations"] = sorted(
            conversations,
            key=lambda item: str(item.get("updated_at", "")),
            reverse=True,
        )[:SESSION_LIMIT]
        _write(data)


def upsert_message(
    conversation_id: str,
    role: str,
    content: str,
    message_id: str,
) -> None:
    """Insert or update one live transcript message without duplicating its chunks."""
    role = str(role or "").strip().lower()
    content = str(content or "").strip()
    message_id = str(message_id or "").strip()
    if role not in {"user", "assistant"}:
        raise ValueError("Conversation role must be 'user' or 'assistant'.")
    if not conversation_id or not message_id or not content:
        return

    now = datetime.now().astimezone().isoformat(timespec="microseconds")
    with _lock, file_lock(HISTORY_PATH):
        data = _read()
        conversations = data["conversations"]
        session = next(
            (item for item in conversations if item.get("id") == conversation_id),
            None,
        )
        if session is None:
            session = {
                "id": conversation_id,
                "created_at": now,
                "updated_at": now,
                "title": "New conversation",
                "messages": [],
            }
            conversations.append(session)

        message = next(
            (item for item in session["messages"]
             if item.get("message_id") == message_id),
            None,
        )
        if message is None:
            message = {"message_id": message_id, "role": role}
            session["messages"].append(message)
        message.update(role=role, content=content, created_at=now)
        session["updated_at"] = now
        first_user_message = next(
            (item for item in session["messages"] if item.get("role") == "user"),
            None,
        )
        if role == "user" and first_user_message is message:
            session["title"] = content[:96].replace("\n", " ").strip() or "New conversation"
        data["conversations"] = sorted(
            conversations,
            key=lambda item: str(item.get("updated_at", "")),
            reverse=True,
        )[:SESSION_LIMIT]
        _write(data)


def replace_last_assistant(
    conversation_id: str,
    content: str,
    expected_content: str,
) -> bool:
    """Replace the newest assistant reply without adding another transcript turn."""
    content = str(content or "").strip()
    if not conversation_id or not content:
        return False

    now = datetime.now().astimezone().isoformat(timespec="microseconds")
    with _lock, file_lock(HISTORY_PATH):
        data = _read()
        session = next(
            (item for item in data["conversations"] if item.get("id") == conversation_id),
            None,
        )
        if session is None:
            return False
        message = next(
            (item for item in reversed(session["messages"])
             if item.get("role") == "assistant"),
            None,
        )
        if message is None or message.get("content") != expected_content:
            return False
        message.update(content=content, created_at=now)
        session["updated_at"] = now
        data["conversations"] = sorted(
            data["conversations"],
            key=lambda item: str(item.get("updated_at", "")),
            reverse=True,
        )[:SESSION_LIMIT]
        _write(data)
    return True


def list_conversations() -> list[dict]:
    with _lock, file_lock(HISTORY_PATH):
        conversations = _read()["conversations"]
        return sorted(
            (
                {
                    "id": str(item.get("id", "")),
                    "title": str(item.get("title", "Conversation")),
                    "created_at": str(item.get("created_at", "")),
                    "updated_at": str(item.get("updated_at", "")),
                    "message_count": len(item.get("messages", [])),
                }
                for item in conversations
                if isinstance(item, dict) and item.get("id")
            ),
            key=lambda item: item["updated_at"],
            reverse=True,
        )


def get_conversation(conversation_id: str) -> dict | None:
    with _lock, file_lock(HISTORY_PATH):
        for item in _read()["conversations"]:
            if isinstance(item, dict) and item.get("id") == conversation_id:
                return item
    return None


def delete_conversation(conversation_id: str) -> bool:
    with _lock, file_lock(HISTORY_PATH):
        data = _read()
        kept = [item for item in data["conversations"]
                if not isinstance(item, dict) or item.get("id") != conversation_id]
        if len(kept) == len(data["conversations"]):
            return False
        data["conversations"] = kept
        _write(data)
        return True


def clear_history() -> int:
    with _lock, file_lock(HISTORY_PATH):
        data = _read()
        count = len(data["conversations"])
        data["conversations"] = []
        _write(data)
        return count
