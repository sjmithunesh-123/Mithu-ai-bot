# config/__init__.py
import json, os, platform
from pathlib import Path

_CONFIG_PATH = Path(__file__).parent / "api_keys.json"

def _platform_os() -> str:
    """Auto-detect OS when config file is absent."""
    return {"Windows": "windows", "Darwin": "mac", "Linux": "linux"}.get(
        platform.system(), "linux"
    )

def get_config() -> dict:
    try:
        with open(_CONFIG_PATH, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {}

def get_os() -> str:
    """Returns: 'windows' | 'mac' | 'linux'"""
    return get_config().get("os_system", _platform_os()).lower()

def is_windows() -> bool: return get_os() == "windows"
def is_mac()     -> bool: return get_os() == "mac"
def is_linux()   -> bool: return get_os() == "linux"


def env_or_config(environment_name: str, config_name: str, default: str = "") -> str:
    return str(os.getenv(environment_name, "")).strip() or str(
        get_config().get(config_name, "") or default
    ).strip()


def get_image_config() -> dict:
    cfg = get_config()
    image_cfg = cfg.get("image_generation") if isinstance(cfg.get("image_generation"), dict) else {}
    return {
        "provider": env_or_config("JARVIS_IMAGE_PROVIDER", "image_provider",
                                  str(image_cfg.get("provider") or "automatic1111")),
        "gemini_api_key": env_or_config("GOOGLE_API_KEY", "gemini_api_key"),
        "openai_api_key": env_or_config("OPENAI_API_KEY", "openai_api_key"),
        "openai_base_url": env_or_config("OPENAI_BASE_URL", "openai_base_url",
                                         "https://api.openai.com/v1"),
        "openai_image_model": env_or_config("OPENAI_IMAGE_MODEL", "openai_image_model",
                                            "gpt-image-1"),
        "stability_api_key": env_or_config("STABILITY_API_KEY", "stability_api_key"),
        "automatic1111_url": env_or_config("AUTOMATIC1111_URL", "automatic1111_url",
                                           ""),
        "automatic1111_model": env_or_config(
            "AUTOMATIC1111_MODEL", "automatic1111_model"
        ),
        "output_dir": str(image_cfg.get("output_dir") or ""),
        "daily_limit": int(image_cfg.get("daily_limit") or 20),
    }


def get_ai_provider() -> str:
    provider = env_or_config(
        "JARVIS_AI_PROVIDER",
        "coding_provider",
        str(get_config().get("sidecar_provider") or ""),
    )
    return "" if provider.lower() in ("gemini", "google", "google-gemini") else provider
