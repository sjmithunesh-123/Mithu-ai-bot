"""Token-protected API for the MITHU AI BOT mobile client."""
from __future__ import annotations

import hmac
import io
import logging
import os
import tempfile
from pathlib import Path
from typing import Literal

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, Query, UploadFile
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field

from core.ai_engine import AIEngine
from core.conversation import ConversationStore


logger = logging.getLogger(__name__)
app = FastAPI(title="MITHU AI BOT Backend", version="1.1")
engine = AIEngine()
MAX_UPLOAD_BYTES = 12 * 1024 * 1024
MAX_IMAGE_PIXELS = 40_000_000
IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp", ".tiff"}
FILE_SUFFIXES = {
    ".pdf", ".txt", ".md", ".rst", ".log", ".docx", ".csv", ".tsv",
    ".xlsx", ".json", ".xml", ".py", ".js", ".ts", ".jsx", ".tsx",
    ".html", ".css", ".java", ".c", ".cpp", ".cs", ".go", ".rs",
    ".rb", ".php", ".swift", ".kt", ".sql", ".yaml", ".toml", ".pptx",
}


def require_token(x_jarvis_token: str = Header(default="", alias="X-Jarvis-Token")) -> None:
    required = str(os.getenv("JARVIS_BACKEND_TOKEN", "")).strip()
    if not required:
        raise HTTPException(
            status_code=503,
            detail="The backend is not configured. Set JARVIS_BACKEND_TOKEN on the server.",
        )
    if len(required) < 32:
        raise HTTPException(
            status_code=503,
            detail="JARVIS_BACKEND_TOKEN must contain at least 32 characters.",
        )
    if not hmac.compare_digest(x_jarvis_token, required):
        raise HTTPException(status_code=401, detail="Invalid MITHU AI BOT backend token.")


class ChatRequest(BaseModel):
    message: str = Field(min_length=1, max_length=20_000)
    conversation_id: str = Field(default="", max_length=128)
    language: Literal["", "en", "ta"] = ""

class ImageRequest(BaseModel):
    prompt: str = Field(min_length=1, max_length=2_000)
    style: str = Field(default="", max_length=80)
    aspect_ratio: Literal["1:1", "16:9", "9:16", "4:3", "3:4"] = "1:1"

class SettingsUpdate(BaseModel):
    language: Literal["en", "ta"]

    class Config:
        extra = "forbid"


def _record_exchange(message: str, reply: str, conversation_id: str) -> str:
    store = ConversationStore(conversation_id or None)
    store.append("user", message)
    store.append("assistant", reply)
    return store.conversation_id


def _chat_turn(message: str, conversation_id: str, language: str) -> dict:
    store = ConversationStore(conversation_id or None)
    reply = engine.chat(message, store.history(), language)
    store.append("user", message)
    store.append("assistant", reply)
    return {"conversation_id": store.conversation_id, "response": reply}


def _safe_filename(filename: str) -> str:
    return Path(filename.replace("\\", "/")).name


async def _read_upload(file: UploadFile) -> bytes:
    content = await file.read(MAX_UPLOAD_BYTES + 1)
    if len(content) > MAX_UPLOAD_BYTES:
        raise HTTPException(status_code=413, detail="Files must be 12 MB or smaller.")
    return content


@app.get("/v1/health")
def health():
    return {
        "status": "ok",
        "backend_configured": bool(str(os.getenv("JARVIS_BACKEND_TOKEN", "")).strip()),
    }


@app.post("/v1/chat", dependencies=[Depends(require_token)])
def chat(request: ChatRequest):
    if not request.message.strip():
        raise HTTPException(status_code=422, detail="Message must not be blank.")
    try:
        return _chat_turn(request.message.strip(), request.conversation_id, request.language)
    except Exception as exc:
        logger.exception("Mobile chat request failed")
        raise HTTPException(status_code=502, detail="The AI service could not complete this request.") from exc


@app.post("/v1/chat/regenerate", dependencies=[Depends(require_token)])
def regenerate_chat(request: ChatRequest):
    from memory.conversation_history import replace_last_assistant

    if not request.message.strip():
        raise HTTPException(status_code=422, detail="Message must not be blank.")
    if not request.conversation_id:
        raise HTTPException(status_code=400, detail="Start a conversation before regenerating.")
    store = ConversationStore(request.conversation_id)
    messages = store.history()
    if (
        len(messages) < 2
        or messages[-1].get("role") != "assistant"
        or messages[-2].get("role") != "user"
    ):
        raise HTTPException(status_code=409, detail="The latest conversation turn cannot be regenerated.")
    latest_prompt = str(messages[-2].get("content") or "")
    if request.message.strip() != latest_prompt:
        raise HTTPException(status_code=409, detail="Regenerate only the latest user message.")
    if latest_prompt.lower().startswith(
        ("analyze the attached image", "analyze attached file")
    ):
        raise HTTPException(
            status_code=409,
            detail="Upload the image or file again to regenerate its analysis.",
        )
    try:
        reply = engine.chat(latest_prompt, messages[:-2], request.language)
        if not replace_last_assistant(
            request.conversation_id,
            reply,
            expected_content=str(messages[-1].get("content") or ""),
        ):
            raise HTTPException(status_code=409, detail="The conversation changed while regenerating.")
        return {"conversation_id": request.conversation_id, "response": reply}
    except HTTPException:
        raise
    except Exception as exc:
        logger.exception("Mobile response regeneration failed")
        raise HTTPException(status_code=502, detail="The AI service could not regenerate this response.") from exc


@app.post("/v1/voice/turn", dependencies=[Depends(require_token)])
def voice_turn(request: ChatRequest):
    """Handle a voice turn after on-device speech recognition."""
    if not request.message.strip():
        raise HTTPException(status_code=422, detail="Voice transcript must not be blank.")
    try:
        return _chat_turn(request.message.strip(), request.conversation_id, request.language)
    except Exception as exc:
        logger.exception("Mobile voice turn failed")
        raise HTTPException(status_code=502, detail="The AI service could not complete this voice turn.") from exc


@app.post("/v1/image/generate", dependencies=[Depends(require_token)])
def generate_image(request: ImageRequest):
    from image_ai.image_generator import generate

    if not request.prompt.strip():
        raise HTTPException(status_code=422, detail="Image prompt must not be blank.")
    try:
        item = generate(
            request.prompt.strip(), style=request.style, aspect_ratio=request.aspect_ratio
        )
    except Exception as exc:
        logger.exception("Mobile image generation failed")
        raise HTTPException(
            status_code=502,
            detail="Image generation failed. Check the image provider configuration and try again.",
        ) from exc
    return {
        "id": item.get("id", ""),
        "prompt": item.get("prompt", request.prompt),
        "provider": item.get("provider", ""),
        "created_at": item.get("created_at", ""),
        "width": item.get("width", 0),
        "height": item.get("height", 0),
        "style": item.get("style", request.style),
        "url": f"/v1/images/{item.get('id', '')}/file",
    }


@app.get("/v1/images/history", dependencies=[Depends(require_token)])
def image_history():
    from image_ai.image_history import list_items

    items = list_items()
    return {
        "images": [
            {
                "id": item.get("id", ""),
                "prompt": item.get("prompt", ""),
                "provider": item.get("provider", ""),
                "created_at": item.get("created_at", ""),
                "width": item.get("width", 0),
                "height": item.get("height", 0),
                "style": item.get("style", ""),
                "url": f"/v1/images/{item.get('id', '')}/file",
            }
            for item in items
        ]
    }


@app.get("/v1/images/{image_id}/file", dependencies=[Depends(require_token)])
def get_image(image_id: str):
    from image_ai.image_history import get
    from image_ai.image_generator import image_output_dir

    if not image_id.isalnum() or len(image_id) > 64:
        raise HTTPException(status_code=404, detail="Image not found.")
    item = get(image_id)
    if not item:
        raise HTTPException(status_code=404, detail="Image not found.")

    root = image_output_dir()
    path = Path(str(item.get("path") or "")).resolve()
    try:
        path.relative_to(root.resolve())
    except ValueError:
        raise HTTPException(status_code=404, detail="Image not found.")
    if not path.is_file():
        raise HTTPException(status_code=404, detail="Image file is no longer available.")
    return FileResponse(path, filename=path.name)


@app.post("/v1/image/analyze", dependencies=[Depends(require_token)])
async def analyze_image(
    file: UploadFile = File(...),
    action: Literal["analyze", "describe", "ocr"] = Form("analyze"),
    question: str = Form(default="", max_length=2_000),
    conversation_id: str = Form(default="", max_length=128),
    language: Literal["en", "ta"] = Form("en"),
    action_query: Literal["analyze", "describe", "ocr"] | None = Query(
        default=None, alias="action"
    ),
    question_query: str | None = Query(default=None, alias="question", max_length=2_000),
):
    action = action_query or action
    question = question if question_query is None else question_query
    suffix = Path(_safe_filename(file.filename or "upload")).suffix.lower()
    if suffix not in IMAGE_SUFFIXES:
        raise HTTPException(status_code=400, detail="Unsupported image format.")
    content = await _read_upload(file)
    if not content:
        raise HTTPException(status_code=400, detail="The uploaded image is empty.")
    try:
        from PIL import Image

        with Image.open(io.BytesIO(content)) as image:
            if image.width * image.height > MAX_IMAGE_PIXELS:
                raise HTTPException(
                    status_code=413,
                    detail="Images must be 40 megapixels or smaller.",
                )
            image.verify()
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=400, detail="The uploaded file is not a valid image.") from exc

    temp_path: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(delete=False, suffix=suffix) as temp:
            temp.write(content)
            temp_path = Path(temp.name)

        from image_ai.image_analyzer import analyze

        analysis_question = question.strip()
        if language == "ta":
            analysis_question = f"Respond in Tamil. {analysis_question}".strip()
        result = await run_in_threadpool(
            analyze, str(temp_path), question=analysis_question, action=action
        )
        recorded_id = conversation_id
        if question.strip():
            recorded_id = _record_exchange(
                f"Analyze the attached image. User question: {question.strip()}",
                result,
                conversation_id,
            )
        return {
            "result": result,
            "conversation_id": recorded_id,
        }
    except HTTPException:
        raise
    except Exception as exc:
        logger.exception("Mobile image analysis failed")
        raise HTTPException(status_code=502, detail="Image analysis failed.") from exc
    finally:
        if temp_path:
            temp_path.unlink(missing_ok=True)
        await file.close()


@app.post("/v1/files/analyze", dependencies=[Depends(require_token)])
async def analyze_file(
    file: UploadFile = File(...),
    question: str = Form(default="", max_length=2_000),
    conversation_id: str = Form(default="", max_length=128),
    language: Literal["en", "ta"] = Form("en"),
):
    filename = _safe_filename(file.filename or "upload")
    suffix = Path(filename).suffix.lower()
    if suffix not in FILE_SUFFIXES:
        raise HTTPException(status_code=400, detail="This file type is not supported.")
    content = await _read_upload(file)
    if not content:
        raise HTTPException(status_code=400, detail="The uploaded file is empty.")

    temp_dir: Path | None = None
    try:
        temp_dir = Path(tempfile.mkdtemp(prefix="mithu-upload-"))
        temp_path = temp_dir / f"upload{suffix}"
        temp_path.write_bytes(content)

        from actions.file_processor import file_processor

        if suffix in {".py", ".js", ".ts", ".jsx", ".tsx", ".html", ".css", ".java", ".c", ".cpp", ".cs", ".go", ".rs", ".rb", ".php", ".swift", ".kt", ".sql"}:
            action = "custom" if question.strip() else "explain"
        elif question.strip() and suffix in {
            ".txt", ".md", ".rst", ".log", ".docx", ".pdf", ".pptx", ".xml",
        }:
            action = "custom"
        elif suffix in {".csv", ".tsv", ".xlsx", ".json", ".xml"}:
            action = "analyze"
        else:
            action = "summarize"

        recorded_prompt = (
            f"Analyze attached file {filename}. User question: {question.strip()}"
            if question.strip()
            else f"Summarize the attached file {filename}."
        )
        result = await run_in_threadpool(
            file_processor,
            {
                "file_path": str(temp_path),
                "action": action,
                "instruction": (
                    f"Respond in Tamil. {question.strip()}"
                    if language == "ta" and question.strip()
                    else question.strip()
                ),
                "save": False,
            },
        )
        result = str(result).replace(str(temp_dir), "temporary storage")
        recorded_id = _record_exchange(recorded_prompt, result, conversation_id)
        return {
            "result": result,
            "conversation_id": recorded_id,
            "filename": filename,
        }
    except HTTPException:
        raise
    except Exception as exc:
        logger.exception("Mobile file analysis failed")
        raise HTTPException(status_code=502, detail="File analysis failed.") from exc
    finally:
        if temp_dir:
            for path in temp_dir.iterdir():
                path.unlink(missing_ok=True)
            temp_dir.rmdir()
        await file.close()


@app.get("/v1/history", dependencies=[Depends(require_token)])
def list_history():
    from memory.conversation_history import list_conversations

    return {"conversations": list_conversations()}


@app.get("/v1/history/{conversation_id}", dependencies=[Depends(require_token)])
def get_history(conversation_id: str):
    from memory.conversation_history import get_conversation

    conversation = get_conversation(conversation_id)
    if not conversation:
        raise HTTPException(status_code=404, detail="Conversation not found.")
    return conversation


@app.delete("/v1/history/{conversation_id}", dependencies=[Depends(require_token)])
def delete_history(conversation_id: str):
    from memory.conversation_history import delete_conversation

    if not delete_conversation(conversation_id):
        raise HTTPException(status_code=404, detail="Conversation not found.")
    return {"deleted": True}


def _clear_history_data():
    from memory.conversation_history import clear_history as clear_conversations
    from image_ai.image_history import clear as clear_images

    return {
        "conversations_deleted": clear_conversations(),
        "images_deleted": clear_images(),
    }


@app.delete("/v1/history", dependencies=[Depends(require_token)])
def clear_history():
    return _clear_history_data()


@app.post("/v1/history/clear", dependencies=[Depends(require_token)])
def clear_history_legacy():
    return _clear_history_data()


@app.get("/v1/settings", dependencies=[Depends(require_token)])
def get_settings():
    from memory.config_manager import load_api_keys

    config = load_api_keys()
    return {
        "language": config.get("mobile_language", "en"),
        "supported_languages": ["en", "ta"],
    }


@app.put("/v1/settings", dependencies=[Depends(require_token)])
def update_settings(request: SettingsUpdate):
    from memory.config_manager import update_config

    update_config(mobile_language=request.language)
    return {"language": request.language, "supported_languages": ["en", "ta"]}
