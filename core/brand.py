"""MITHU AI BOT application identity."""

APP_NAME = "MITHU AI BOT"
APP_OWNER = "Mithunesh S"
APP_TAGLINE = "Your Personal Intelligent AI Assistant."
DEFAULT_ASSISTANT_NAME = APP_NAME


def assistant_name_or_default(value: object) -> str:
    """Return a configured assistant name, replacing the former default brand."""
    name = str(value or "").strip()
    if not name or name.casefold().replace(".", "") == "jarvis":
        return DEFAULT_ASSISTANT_NAME
    return name
