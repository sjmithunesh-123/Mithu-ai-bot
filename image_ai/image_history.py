from __future__ import annotations

import json
import os
import threading
import uuid
from datetime import date, datetime
from pathlib import Path

from memory.file_lock import file_lock
import sys


def _base_dir() -> Path:
    if getattr(sys, "frozen", False):
        return Path(sys.executable).parent
    return Path(__file__).resolve().parent.parent


HISTORY_PATH = _base_dir() / "memory" / "image_history.json"
_lock = threading.RLock()


def _read() -> dict:
    if not HISTORY_PATH.exists():
        return {"version": 1, "items": []}
    try:
        data = json.loads(HISTORY_PATH.read_text(encoding="utf-8"))
        if isinstance(data, dict) and isinstance(data.get("items"), list):
            return data
    except Exception:
        pass
    return {"version": 1, "items": []}


def _write(data: dict) -> None:
    HISTORY_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp = HISTORY_PATH.with_name(HISTORY_PATH.name + ".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(tmp, HISTORY_PATH)


def add(prompt: str, path: str, provider: str, width: int, height: int,
        style: str = "") -> dict:
    now = datetime.now().astimezone().isoformat(timespec="seconds")
    item = {
        "id": uuid.uuid4().hex,
        "created_at": now,
        "prompt": str(prompt or "")[:4000],
        "path": str(path or ""),
        "provider": str(provider or ""),
        "width": int(width),
        "height": int(height),
        "style": str(style or ""),
    }
    with _lock, file_lock(HISTORY_PATH):
        data = _read()
        data["items"].insert(0, item)
        data["items"] = data["items"][:200]
        _write(data)
    return item


def list_items(limit: int = 50) -> list[dict]:
    with _lock, file_lock(HISTORY_PATH):
        return list(_read().get("items", [])[:max(1, min(200, int(limit)))])


def get(item_id: str) -> dict | None:
    with _lock, file_lock(HISTORY_PATH):
        for item in _read().get("items", []):
            if item.get("id") == item_id:
                return dict(item)
    return None


def clear() -> int:
    with _lock, file_lock(HISTORY_PATH):
        data = _read()
        count = len(data["items"])
        data["items"] = []
        _write(data)
    return count


def count_today() -> int:
    today = date.today().isoformat()
    with _lock, file_lock(HISTORY_PATH):
        return sum(
            1 for item in _read().get("items", [])
            if str(item.get("created_at", "")).startswith(today)
        )
