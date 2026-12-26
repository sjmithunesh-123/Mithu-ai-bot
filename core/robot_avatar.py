"""Painted, animated robot companion for the central HUD."""
from __future__ import annotations

import math
import random

from PyQt6.QtCore import QLineF, QRectF, Qt
from PyQt6.QtGui import (
    QBrush,
    QColor,
    QLinearGradient,
    QPainter,
    QPainterPath,
    QPen,
    QRadialGradient,
)


def _alpha(color: QColor, value: int) -> QColor:
    result = QColor(color)
    result.setAlpha(max(0, min(255, int(value))))
    return result


class RobotCompanion:
    """A small metallic companion with state-driven facial animation."""

    SPAN = 3.28

    def __init__(self) -> None:
        self._time = 0.0
        self._amp = 0.0
        self._mouth = 0.0
        self._mouth_wide = 0.0
        self._blink = 0.0
        self._blink_at = 2.5
        self._state = "INITIALISING"
        self._speaking = False
        self._muted = False
        self._gaze = [0.0, 0.0]
        self._glance: tuple[float, float, float] | None = None

    def glance(self, dx: float, dy: float, hold: float = 1.1) -> None:
        self._glance = (
            max(-1.0, min(1.0, float(dx))),
            max(-1.0, min(1.0, float(dy))),
            self._time + max(0.0, float(hold)),
        )

    def step(
        self,
        dt: float,
        amp: float,
        speaking: bool = False,
        muted: bool = False,
        state: str = "IDLE",
        v_open: float | None = None,
        v_wide: float | None = None,
        v_level: float | None = None,
        v_seq=None,
        v_hop: float = 0.02,
    ) -> None:
        dt = max(0.0, min(0.1, float(dt)))
        self._time += dt
        self._amp = max(0.0, min(1.0, float(amp)))
        self._speaking = bool(speaking)
        self._muted = bool(muted)
        self._state = str(state or "IDLE").upper()

        if self._speaking and not self._muted:
            openness = max(0.0, float(v_open or 0.0))
            level = max(0.0, float(v_level or 0.0))
            wide = max(-1.0, min(1.0, float(v_wide or 0.0)))
            if v_seq:
                openness = max(openness, max((float(frame[1]) for frame in v_seq), default=0.0))
                level = max(level, max((float(frame[0]) for frame in v_seq), default=0.0))
            target = max(self._amp * 2.4, openness * min(1.0, level * 4.0))
        else:
            target = 0.0
            wide = 0.0
        self._mouth += (target - self._mouth) * min(1.0, dt * (19.0 if target > self._mouth else 10.0))
        self._mouth_wide += (wide - self._mouth_wide) * min(1.0, dt * 14.0)

        if self._blink > 0.0:
            self._blink = max(0.0, self._blink - dt * 9.0)
        elif self._time >= self._blink_at and self._state not in ("SLEEPING", "MUTED"):
            self._blink = 1.0
            self._blink_at = self._time + random.uniform(2.8, 5.2)

        if self._glance and self._time < self._glance[2]:
            gx, gy = self._glance[:2]
        else:
            self._glance = None
            gx, gy = (0.0, 0.0)
            if self._state in ("THINKING", "PROCESSING"):
                gx, gy = 0.25, -0.12
            elif self._state in ("SLEEPING", "MUTED"):
                gy = 0.18
        smoothing = min(1.0, dt * 5.5)
        self._gaze[0] += (gx - self._gaze[0]) * smoothing
        self._gaze[1] += (gy - self._gaze[1]) * smoothing

    def paint(
        self,
        painter: QPainter,
        cx: float,
        cy: float,
        radius: float,
        primary: QColor,
        accent: QColor,
        bg: QColor | None = None,
    ) -> None:
        if radius <= 0:
            return
        state = self._state
        error = state in ("ERROR", "FAILED")
        listening = state == "LISTENING" and not self._muted
        happy = state == "HAPPY"
        working = state in ("THINKING", "PROCESSING", "GENERATING_IMAGE",
                            "ANALYZING_IMAGE", "CODING")
        glow = QColor("#ff6677") if error else QColor(primary)
        eyes = QColor("#64dcff") if not error else QColor("#ff8a97")
        if state in ("GENERATING_IMAGE", "CODING"):
            glow = QColor("#b58cff")
            eyes = QColor("#c7a8ff")
        elif state == "ANALYZING_IMAGE":
            glow = QColor("#55e6c1")
            eyes = QColor("#86f4dc")
        if self._muted:
            eyes = QColor("#738a9a")

        painter.save()
        painter.translate(cx, cy + math.sin(self._time * 1.35) * radius * 0.025)
        painter.scale(radius, radius)
        painter.setRenderHint(QPainter.RenderHint.Antialiasing)

        aura = QRadialGradient(0.0, 0.2, 1.85)
        aura.setColorAt(0.0, _alpha(glow, 38 + int(self._amp * 35)))
        aura.setColorAt(0.55, _alpha(glow, 17))
        aura.setColorAt(1.0, _alpha(glow, 0))
        painter.setPen(Qt.PenStyle.NoPen)
        painter.setBrush(QBrush(aura))
        painter.drawEllipse(QRectF(-1.85, -1.6, 3.7, 3.7))

        if listening:
            pulse = (self._time * 0.65) % 1.0
            for index in range(3):
                progress = (pulse + index / 3.0) % 1.0
                ring = 0.94 + progress * 0.42
                painter.setBrush(Qt.BrushStyle.NoBrush)
                painter.setPen(QPen(_alpha(eyes, int(110 * (1.0 - progress))), 0.014))
                painter.drawEllipse(QRectF(-ring, -0.53 - ring, ring * 2, ring * 2))
            for side in (-1, 1):
                for index in range(3):
                    height = 0.10 + 0.12 * math.sin(self._time * 8.0 + index * 0.9) ** 2
                    x = side * (1.0 + index * 0.09)
                    painter.setPen(QPen(_alpha(eyes, 130 + index * 30), 0.025))
                    painter.drawLine(QLineF(x, -0.25, x, -0.25 - height))

        shadow = QRadialGradient(0.0, 1.82, 0.86)
        shadow.setColorAt(0.0, _alpha(glow, 75))
        shadow.setColorAt(1.0, _alpha(glow, 0))
        painter.setBrush(QBrush(shadow))
        painter.setPen(Qt.PenStyle.NoPen)
        painter.drawEllipse(QRectF(-0.86, 1.54, 1.72, 0.56))

        self._paint_body(painter, eyes, glow)
        self._paint_head(painter, eyes, glow, happy, error)
        painter.restore()

    @staticmethod
    def _metal_gradient(x1: float, y1: float, x2: float, y2: float) -> QLinearGradient:
        gradient = QLinearGradient(x1, y1, x2, y2)
        gradient.setColorAt(0.0, QColor("#ffffff"))
        gradient.setColorAt(0.42, QColor("#dce9f0"))
        gradient.setColorAt(0.76, QColor("#aabdc9"))
        gradient.setColorAt(1.0, QColor("#718b9a"))
        return gradient

    def _paint_body(self, painter: QPainter, eyes: QColor, glow: QColor) -> None:
        painter.setPen(QPen(QColor("#6e8999"), 0.025))
        painter.setBrush(self._metal_gradient(-0.6, 0.35, 0.6, 1.5))
        painter.drawRoundedRect(QRectF(-0.53, 0.37, 1.06, 1.08), 0.25, 0.25)

        for side in (-1, 1):
            painter.setPen(QPen(QColor("#849aa7"), 0.022))
            painter.setBrush(self._metal_gradient(-0.9, 0.45, 0.9, 1.1))
            painter.drawRoundedRect(QRectF(side * 0.67 - 0.13, 0.48, 0.26, 0.77), 0.13, 0.13)
            painter.setPen(QPen(QColor("#768d9c"), 0.02))
            painter.setBrush(self._metal_gradient(-0.4, 1.25, 0.5, 1.82))
            painter.drawRoundedRect(QRectF(side * 0.27 - 0.12, 1.32, 0.24, 0.55), 0.11, 0.11)
            painter.setBrush(self._metal_gradient(-0.4, 1.7, 0.4, 2.08))
            painter.drawRoundedRect(QRectF(side * 0.27 - 0.22, 1.78, 0.42, 0.19), 0.09, 0.09)

        painter.setPen(QPen(_alpha(eyes, 125), 0.025))
        painter.setBrush(_alpha(glow, 32))
        painter.drawEllipse(QRectF(-0.19, 0.61, 0.38, 0.38))
        painter.setPen(QPen(_alpha(eyes, 210), 0.035))
        painter.setBrush(_alpha(eyes, 20))
        painter.drawEllipse(QRectF(-0.12, 0.68, 0.24, 0.24))
        painter.setPen(QPen(_alpha(QColor("#587180"), 175), 0.012))
        painter.setBrush(Qt.BrushStyle.NoBrush)
        painter.drawLine(QLineF(-0.34, 0.45, 0.34, 0.45))
        painter.setPen(QPen(_alpha(eyes, 145), 0.012))
        painter.drawLine(QLineF(-0.20, 1.17, 0.20, 1.17))
        painter.drawLine(QLineF(-0.13, 1.22, 0.13, 1.22))

    def _paint_head(
        self,
        painter: QPainter,
        eyes: QColor,
        glow: QColor,
        happy: bool,
        error: bool,
    ) -> None:
        tilt = math.sin(self._time * 0.72) * 1.3
        if self._state in ("THINKING", "PROCESSING"):
            tilt += 2.0
        painter.save()
        painter.translate(0.0, -0.48)
        painter.rotate(tilt)
        painter.translate(0.0, 0.48)

        for side in (-1, 1):
            painter.setPen(QPen(QColor("#718a98"), 0.025))
            painter.setBrush(self._metal_gradient(-1.0, -0.9, 1.0, -0.1))
            painter.drawRoundedRect(QRectF(side * 0.83 - 0.14, -0.62, 0.28, 0.44), 0.12, 0.12)
            painter.setPen(QPen(_alpha(eyes, 210), 0.018))
            painter.setBrush(_alpha(eyes, 95))
            painter.drawEllipse(QRectF(side * 0.83 - 0.055, -0.51, 0.11, 0.20))

        painter.setPen(QPen(QColor("#637d8d"), 0.035))
        painter.setBrush(self._metal_gradient(-0.8, -1.2, 0.6, 0.1))
        painter.drawRoundedRect(QRectF(-0.78, -1.21, 1.56, 1.46), 0.40, 0.40)

        face = QPainterPath()
        face.addRoundedRect(QRectF(-0.65, -0.84, 1.30, 0.94), 0.29, 0.29)
        painter.setPen(QPen(QColor("#314958"), 0.024))
        painter.setBrush(QColor("#102633"))
        painter.drawPath(face)

        painter.setPen(Qt.PenStyle.NoPen)
        for x in (-0.34, 0.34):
            eye_h = 0.29 * (1.0 - self._blink)
            eye_y = -0.50 + (0.145 - eye_h / 2)
            if eye_h < 0.035:
                painter.setPen(QPen(_alpha(eyes, 230), 0.035))
                painter.drawLine(QLineF(x - 0.15, -0.50, x + 0.15, -0.50))
                painter.setPen(Qt.PenStyle.NoPen)
                continue
            eye_x = x + self._gaze[0] * 0.035
            eye_y += self._gaze[1] * 0.035
            eye_glow = QRadialGradient(eye_x, eye_y, 0.23)
            eye_glow.setColorAt(0.0, QColor("#f4ffff"))
            eye_glow.setColorAt(0.22, eyes)
            eye_glow.setColorAt(1.0, _alpha(eyes, 110))
            painter.setBrush(QBrush(eye_glow))
            painter.drawEllipse(QRectF(eye_x - 0.155, eye_y - eye_h / 2, 0.31, eye_h))
            painter.setPen(QPen(_alpha(eyes, 125), 0.04))
            painter.setBrush(Qt.BrushStyle.NoBrush)
            painter.drawEllipse(QRectF(eye_x - 0.19, eye_y - eye_h / 2 - 0.025, 0.38, eye_h + 0.05))
            painter.setPen(Qt.PenStyle.NoPen)

        if self._speaking and not self._muted:
            mouth_h = 0.045 + self._mouth * 0.17
            mouth_w = 0.16 + self._mouth * (0.18 + self._mouth_wide * 0.055)
            painter.setPen(QPen(_alpha(eyes, 230), 0.025))
            painter.setBrush(QColor("#07141c"))
            painter.drawEllipse(QRectF(-mouth_w / 2, -0.13 - mouth_h / 2, mouth_w, mouth_h))
            if mouth_h > 0.12:
                painter.setPen(Qt.PenStyle.NoPen)
                painter.setBrush(_alpha(QColor("#ffffff"), 190))
                painter.drawRoundedRect(QRectF(-mouth_w * 0.28, -0.14, mouth_w * 0.56, 0.025), 0.01, 0.01)
        else:
            smile = QPainterPath()
            smile.moveTo(-0.19, -0.15)
            smile_y = -0.04 if happy else (-0.28 if error else -0.07)
            smile.quadTo(0.0, smile_y, 0.19, -0.15)
            mouth_color = QColor("#ff9ca6") if error else eyes
            painter.setPen(QPen(_alpha(mouth_color, 235), 0.032))
            painter.setBrush(Qt.BrushStyle.NoBrush)
            painter.drawPath(smile)

        painter.setPen(Qt.PenStyle.NoPen)
        painter.setBrush(self._metal_gradient(-0.1, -1.3, 0.1, -0.9))
        painter.drawRoundedRect(QRectF(-0.035, -1.28, 0.07, 0.23), 0.035, 0.035)
        painter.setBrush(_alpha(glow, 190))
        painter.drawEllipse(QRectF(-0.055, -1.11, 0.11, 0.08))
        painter.restore()

        painter.setPen(QPen(_alpha(glow, 105), 0.018))
        painter.setBrush(Qt.BrushStyle.NoBrush)
        painter.drawArc(QRectF(-0.57, -1.14, 1.14, 1.20), 20 * 16, 140 * 16)
