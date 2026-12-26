from __future__ import annotations

STATES = (
    "IDLE",
    "LISTENING",
    "THINKING",
    "SPEAKING",
    "GENERATING_IMAGE",
    "ANALYZING_IMAGE",
    "CODING",
    "HAPPY",
    "ERROR",
)

STATUS_LABELS = {
    "IDLE": "READY",
    "LISTENING": "I'M LISTENING",
    "THINKING": "THINKING",
    "SPEAKING": "SPEAKING",
    "GENERATING_IMAGE": "CREATING YOUR IMAGE",
    "ANALYZING_IMAGE": "ANALYZING IMAGE",
    "CODING": "WRITING CODE",
    "HAPPY": "HERE FOR YOU",
    "ERROR": "LET'S TRY AGAIN",
}


def normalize(state: str) -> str:
    value = str(state or "IDLE").upper().strip()
    return value if value in STATES else "IDLE"


def label(state: str) -> str:
    return STATUS_LABELS.get(normalize(state), "READY")
