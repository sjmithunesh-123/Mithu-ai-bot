"""Chat-first workspace pages for the desktop JARVIS application."""
from __future__ import annotations

import shutil
import threading
import uuid
from pathlib import Path
from typing import Callable

from PyQt6.QtCore import QObject, Qt, QTimer, pyqtSignal
from PyQt6.QtGui import QPixmap
from PyQt6.QtWidgets import (
    QApplication,
    QComboBox,
    QFileDialog,
    QFrame,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QListWidget,
    QListWidgetItem,
    QMessageBox,
    QPushButton,
    QScrollArea,
    QSizePolicy,
    QStackedWidget,
    QTextBrowser,
    QTextEdit,
    QVBoxLayout,
    QWidget,
)

from core.brand import APP_TAGLINE
from gui.style import mono_font, px_font
from gui.theme import C
from image_ai import image_history
from memory import conversation_history


_BG = C.BAR_BG
_SIDEBAR = C.PANEL
_CARD = C.PANEL2
_CARD_HI = C.PRI_GHO
_BORDER = C.BORDER
_BORDER_STRONG = C.BORDER_B
_TEXT = C.WHITE
_MUTED = C.TEXT_MED
_BLUE = C.PRI
_GREEN = C.GREEN
_RED = C.RED
_BRAND = "JARVIS AI"

_BASE_STYLE = f"""
QWidget {{ color: {_TEXT}; font-size: 13px; }}
QWidget#JarvisWorkspace {{ background: {_BG}; }}
QFrame#Sidebar {{ background: {_SIDEBAR}; border-right: 1px solid {_BORDER}; }}
QWidget#WorkspaceHeader {{ background: {_BG}; border-bottom: 1px solid {_BORDER}; }}
QFrame#Surface, QFrame#AssistantMessage {{ background: {_CARD}; border: 1px solid {_BORDER}; border-radius: 16px; }}
QFrame#UserMessage {{ background: {_SIDEBAR}; border: 1px solid {_BORDER}; border-radius: 16px; }}
QFrame#Card {{ background: {_CARD}; border: 1px solid {_BORDER}; border-radius: 16px; }}
QTextBrowser {{ background: {_CARD}; color: {_TEXT}; border: 1px solid {_BORDER}; border-radius: 14px; padding: 12px; }}
QLabel#Muted {{ color: {_MUTED}; }}
QLabel#Title {{ color: {_TEXT}; font-size: 21px; font-weight: 700; }}
QLabel#PageTitle {{ color: {_TEXT}; font-size: 28px; font-weight: 650; }}
QLabel#Accent {{ color: {_BLUE}; font-weight: 650; }}
QLabel#Badge {{ color: {_BLUE}; background: {_CARD_HI}; border: 1px solid {_BORDER}; border-radius: 9px; padding: 5px 9px; font-size: 10px; font-weight: 700; }}
QLineEdit, QTextEdit, QComboBox {{
    background: {_CARD}; color: {_TEXT}; border: 1px solid {_BORDER};
    border-radius: 11px; padding: 11px 12px;
    selection-background-color: {_BLUE}; selection-color: {C.DARK};
}}
QLineEdit:hover, QTextEdit:hover, QComboBox:hover {{ border-color: {_BORDER_STRONG}; }}
QLineEdit:focus, QTextEdit:focus, QComboBox:focus {{ border-color: {_BLUE}; }}
QPushButton {{
    background: {_CARD}; color: {_TEXT}; border: 1px solid {_BORDER};
    border-radius: 10px; padding: 9px 14px; min-height: 20px;
}}
QPushButton:hover {{ background: {_CARD_HI}; border-color: {_BORDER_STRONG}; }}
QPushButton:pressed {{ background: {_BORDER}; }}
QPushButton:disabled {{ color: {_MUTED}; border-color: {_BORDER}; }}
QPushButton#Primary {{
    background: {_BLUE}; border: 1px solid {_BLUE}; color: {C.DARK};
    font-weight: 700; min-height: 22px;
}}
QPushButton#Primary:hover {{ background: {_TEXT}; border-color: {_TEXT}; }}
QPushButton#Nav {{ text-align: left; border: 1px solid transparent; border-radius: 10px; background: transparent; color: {_MUTED}; padding: 9px 12px; }}
QPushButton#Nav:checked {{ background: {_CARD_HI}; color: {_BLUE}; border-color: {_BORDER}; }}
QPushButton#Nav:hover {{ background: {_CARD_HI}; color: {_TEXT}; border-color: {_BORDER}; }}
QPushButton#History {{ text-align: left; border: 1px solid transparent; border-radius: 8px; background: transparent; color: {_MUTED}; padding: 8px 10px; }}
QPushButton#History:hover {{ background: {_CARD_HI}; color: {_TEXT}; border-color: {_BORDER}; }}
QPushButton#Quiet {{ border: none; background: transparent; color: {_MUTED}; padding: 5px 8px; }}
QPushButton#Quiet:hover {{ background: {_CARD_HI}; color: {_BLUE}; }}
QPushButton#Danger {{ border-color: {_RED}; color: {_RED}; }}
QPushButton#Danger:hover {{ background: {_SIDEBAR}; border-color: {_RED}; }}
QScrollArea {{ border: none; background: transparent; }}
QScrollBar:vertical {{ background: transparent; width: 8px; margin: 3px 0; }}
QScrollBar::handle:vertical {{ background: {_BORDER_STRONG}; border-radius: 4px; min-height: 24px; }}
QScrollBar::add-line:vertical, QScrollBar::sub-line:vertical {{ height: 0; }}
QScrollBar:horizontal {{ background: transparent; height: 8px; margin: 0 3px; }}
QScrollBar::handle:horizontal {{ background: {_BORDER_STRONG}; border-radius: 4px; min-width: 24px; }}
QScrollBar::add-line:horizontal, QScrollBar::sub-line:horizontal {{ width: 0; }}
QComboBox QAbstractItemView {{ background: {_CARD}; color: {_TEXT}; border: 1px solid {_BORDER_STRONG}; selection-background-color: {_CARD_HI}; }}
QListWidget {{ background: {_CARD}; border: 1px solid {_BORDER}; border-radius: 12px; padding: 5px; selection-background-color: {_CARD_HI}; }}
"""


class _WorkSignals(QObject):
    result = pyqtSignal(object)
    error = pyqtSignal(str)
    progress = pyqtSignal(str)


def _start_work(signals: _WorkSignals, work: Callable[[], object]) -> None:
    def run() -> None:
        try:
            signals.result.emit(work())
        except Exception as exc:
            signals.error.emit(str(exc) or exc.__class__.__name__)

    threading.Thread(target=run, daemon=True).start()


class _Composer(QTextEdit):
    send_requested = pyqtSignal()

    def keyPressEvent(self, event) -> None:
        if event.key() in (Qt.Key.Key_Return, Qt.Key.Key_Enter) and (
            event.modifiers() & Qt.KeyboardModifier.ControlModifier
        ):
            self.send_requested.emit()
            return
        super().keyPressEvent(event)


class MessageCard(QFrame):
    def __init__(
        self,
        role: str,
        content: str,
        regenerate: Callable[[], None] | None = None,
        parent: QWidget | None = None,
    ):
        super().__init__(parent)
        self.role = role
        self.setObjectName("UserMessage" if role == "user" else "AssistantMessage")
        self.setSizePolicy(QSizePolicy.Policy.Expanding, QSizePolicy.Policy.Minimum)
        self.setMaximumWidth(1080)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(20, 15, 20, 15)
        layout.setSpacing(9)

        header = QHBoxLayout()
        title = QLabel("You" if role == "user" else _BRAND)
        title.setObjectName("Accent" if role == "assistant" else "Muted")
        header.addWidget(title)
        header.addStretch()
        copy_button = QPushButton("Copy")
        copy_button.setObjectName("Quiet")
        copy_button.setFixedWidth(66)
        copy_button.clicked.connect(lambda: QApplication.clipboard().setText(self.content))
        header.addWidget(copy_button)
        if role == "assistant" and regenerate is not None:
            retry = QPushButton("Regenerate")
            retry.setObjectName("Quiet")
            retry.clicked.connect(regenerate)
            header.addWidget(retry)
        layout.addLayout(header)

        self.body = QTextBrowser()
        self.body.setOpenExternalLinks(True)
        self.body.setFrameShape(QFrame.Shape.NoFrame)
        self.body.setHorizontalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAlwaysOff)
        self.body.setVerticalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAlwaysOff)
        self.body.setStyleSheet(
            "QTextBrowser { background: transparent; border: none; padding: 0; }"
        )
        self.body.setFont(px_font(13))
        self.body.document().setDefaultStyleSheet(
            f"body {{ color: {_TEXT}; }} "
            f"pre {{ background: {C.DARK}; padding: 10px; white-space: pre-wrap; }} "
            f"code {{ color: {C.TEXT_MED}; }}"
        )
        layout.addWidget(self.body)
        self.update_content(content)

    def update_content(self, content: str) -> None:
        self.content = str(content or "")
        self.body.setMarkdown(self.content)
        self.body.document().adjustSize()
        height = int(self.body.document().size().height()) + 12
        self.body.setFixedHeight(max(34, min(height, 540)))


class _ImageGeneratorPage(QWidget):
    def __init__(self):
        super().__init__()
        self._signals: _WorkSignals | None = None
        self._latest: dict | None = None
        self._pixmap: QPixmap | None = None
        root = QVBoxLayout(self)
        root.setContentsMargins(32, 24, 32, 24)
        root.setSpacing(15)

        heading = QLabel("Image generator")
        heading.setObjectName("PageTitle")
        root.addWidget(heading)
        root.addWidget(QLabel("Create an original image with your configured image provider."))

        self.prompt = QTextEdit()
        self.prompt.setPlaceholderText("Describe the image you want to create...")
        self.prompt.setFixedHeight(88)
        root.addWidget(self.prompt)

        options = QHBoxLayout()
        self.style = QComboBox()
        self.style.addItems(["Realistic", "Cinematic", "3D", "Cartoon", "Artistic", "Logo", "Poster"])
        self.ratio = QComboBox()
        self.ratio.addItems(["1:1", "16:9", "9:16", "4:3", "3:2", "3:4", "2:3"])
        self.generate_button = QPushButton("Generate image")
        self.generate_button.setObjectName("Primary")
        self.generate_button.clicked.connect(self.generate)
        options.addWidget(QLabel("Style"))
        options.addWidget(self.style)
        options.addWidget(QLabel("Aspect ratio"))
        options.addWidget(self.ratio)
        options.addStretch()
        options.addWidget(self.generate_button)
        root.addLayout(options)

        self.status = QLabel("")
        self.status.setObjectName("Muted")
        root.addWidget(self.status)
        self.preview = QLabel("Your generated image will appear here.")
        self.preview.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.preview.setMinimumHeight(230)
        self.preview.setStyleSheet(
            f"background: {_SIDEBAR}; border: 1px dashed {_BORDER}; border-radius: 14px;"
        )
        root.addWidget(self.preview, stretch=1)

        actions = QHBoxLayout()
        self.save_button = QPushButton("Save image")
        self.copy_button = QPushButton("Copy image")
        self.regenerate_button = QPushButton("Regenerate")
        for button in (self.save_button, self.copy_button, self.regenerate_button):
            button.setEnabled(False)
            actions.addWidget(button)
        actions.addStretch()
        root.addLayout(actions)
        self.save_button.clicked.connect(self.save_image)
        self.copy_button.clicked.connect(self.copy_image)
        self.regenerate_button.clicked.connect(self.generate)

        history_header = QHBoxLayout()
        history_header.addWidget(QLabel("Recent images"))
        refresh = QPushButton("Refresh")
        refresh.clicked.connect(self.refresh_history)
        history_header.addStretch()
        history_header.addWidget(refresh)
        root.addLayout(history_header)
        self.history = QListWidget()
        self.history.setMaximumHeight(112)
        self.history.itemClicked.connect(self._open_history_item)
        root.addWidget(self.history)
        self.refresh_history()

    def generate(self) -> None:
        prompt = self.prompt.toPlainText().strip()
        if not prompt:
            self.status.setText("Enter a prompt before generating an image.")
            return
        self.generate_button.setEnabled(False)
        self.regenerate_button.setEnabled(False)
        self.status.setText("Preparing your image...")
        signals = _WorkSignals(self)
        self._signals = signals
        signals.progress.connect(self.status.setText)
        signals.result.connect(self._generated)
        signals.error.connect(self._failed)
        style = self.style.currentText().lower()
        ratio = self.ratio.currentText()

        def work():
            from image_ai.image_generator import generate
            return generate(
                prompt,
                style=style,
                aspect_ratio=ratio,
                progress=signals.progress.emit,
            )

        _start_work(signals, work)

    def _generated(self, item: object) -> None:
        if not isinstance(item, dict):
            self._failed("Image provider returned an invalid result.")
            return
        self._latest = item
        self._show_image(str(item.get("path") or ""))
        self.status.setText("Image ready. It was saved to your generated images folder.")
        self.generate_button.setEnabled(True)
        self.regenerate_button.setEnabled(True)
        self.refresh_history()

    def _failed(self, message: str) -> None:
        self.status.setText(f"Image generation failed: {message}")
        self.generate_button.setEnabled(True)
        self.regenerate_button.setEnabled(self._latest is not None)

    def _show_image(self, path: str) -> None:
        pixmap = QPixmap(path)
        if pixmap.isNull():
            self.status.setText(f"Image could not be opened: {path}")
            self._pixmap = None
            self.save_button.setEnabled(False)
            self.copy_button.setEnabled(False)
            return
        self._pixmap = pixmap
        self.preview.setPixmap(
            pixmap.scaled(
                self.preview.size(),
                Qt.AspectRatioMode.KeepAspectRatio,
                Qt.TransformationMode.SmoothTransformation,
            )
        )
        self.preview.setText("")
        self.save_button.setEnabled(True)
        self.copy_button.setEnabled(True)

    def resizeEvent(self, event) -> None:
        super().resizeEvent(event)
        if self._pixmap:
            self.preview.setPixmap(
                self._pixmap.scaled(
                    self.preview.size(),
                    Qt.AspectRatioMode.KeepAspectRatio,
                    Qt.TransformationMode.SmoothTransformation,
                )
            )

    def save_image(self) -> None:
        path = str((self._latest or {}).get("path") or "")
        if not path or not Path(path).is_file():
            self.status.setText("The generated image file is no longer available.")
            return
        target, _ = QFileDialog.getSaveFileName(
            self, "Save generated image", Path(path).name, "PNG image (*.png)"
        )
        if not target:
            return
        try:
            shutil.copy2(path, target)
        except OSError as exc:
            self.status.setText(f"Could not save the image: {exc}")
            return
        self.status.setText(f"Image saved to {target}")

    def copy_image(self) -> None:
        if self._pixmap:
            QApplication.clipboard().setPixmap(self._pixmap)
            self.status.setText("Image copied to the clipboard.")

    def refresh_history(self) -> None:
        self.history.clear()
        try:
            items = image_history.list_items(30)
        except (OSError, ValueError) as exc:
            self.status.setText(f"Could not load image history: {exc}")
            return
        for item in items:
            row = QListWidgetItem(
                f"{item.get('prompt', 'Generated image')[:76]}  ·  {item.get('created_at', '')[:16]}"
            )
            row.setData(Qt.ItemDataRole.UserRole, item)
            self.history.addItem(row)

    def _open_history_item(self, row: QListWidgetItem) -> None:
        item = row.data(Qt.ItemDataRole.UserRole)
        if isinstance(item, dict):
            self._latest = item
            self.prompt.setPlainText(str(item.get("prompt") or ""))
            self._show_image(str(item.get("path") or ""))


class _VisionPage(QWidget):
    def __init__(self):
        super().__init__()
        self._signals: _WorkSignals | None = None
        self._path = ""
        root = QVBoxLayout(self)
        root.setContentsMargins(32, 24, 32, 24)
        root.setSpacing(14)
        heading = QLabel("AI vision")
        heading.setObjectName("PageTitle")
        root.addWidget(heading)
        root.addWidget(QLabel("Upload an image to ask questions, describe the scene, or extract text."))

        upload_row = QHBoxLayout()
        self.path_label = QLabel("No image selected")
        self.path_label.setObjectName("Muted")
        upload = QPushButton("Choose image")
        upload.clicked.connect(self.choose_image)
        upload_row.addWidget(self.path_label, stretch=1)
        upload_row.addWidget(upload)
        root.addLayout(upload_row)

        self.preview = QLabel("Image preview")
        self.preview.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.preview.setMinimumHeight(160)
        self.preview.setMaximumHeight(245)
        self.preview.setStyleSheet(
            f"background: {_SIDEBAR}; border: 1px dashed {_BORDER}; border-radius: 12px;"
        )
        root.addWidget(self.preview)
        self.question = QLineEdit()
        self.question.setPlaceholderText("Ask a question about the image...")
        root.addWidget(self.question)
        controls = QHBoxLayout()
        self.analyze_button = QPushButton("Analyze image")
        self.analyze_button.setObjectName("Primary")
        self.ocr_button = QPushButton("Extract text (OCR)")
        self.analyze_button.clicked.connect(lambda: self.analyze("qa"))
        self.ocr_button.clicked.connect(lambda: self.analyze("ocr"))
        controls.addWidget(self.analyze_button)
        controls.addWidget(self.ocr_button)
        controls.addStretch()
        root.addLayout(controls)
        self.status = QLabel("")
        self.status.setObjectName("Muted")
        root.addWidget(self.status)
        self.result = QTextBrowser()
        self.result.setOpenExternalLinks(True)
        self.result.setObjectName("Surface")
        root.addWidget(self.result, stretch=1)

    def choose_image(self) -> None:
        path, _ = QFileDialog.getOpenFileName(
            self, "Choose an image", "", "Images (*.png *.jpg *.jpeg *.webp *.bmp *.gif *.tiff)"
        )
        if not path:
            return
        pixmap = QPixmap(path)
        if pixmap.isNull():
            self.status.setText("The selected file could not be opened as an image.")
            return
        self._path = path
        self.path_label.setText(Path(path).name)
        self.preview.setPixmap(
            pixmap.scaled(
                self.preview.size(),
                Qt.AspectRatioMode.KeepAspectRatio,
                Qt.TransformationMode.SmoothTransformation,
            )
        )
        self.preview.setText("")
        self.status.setText("")

    def analyze(self, action: str) -> None:
        if not self._path:
            self.status.setText("Choose an image first.")
            return
        question = self.question.text().strip()
        if action == "qa" and not question:
            action = "analyze"
        self.analyze_button.setEnabled(False)
        self.ocr_button.setEnabled(False)
        self.status.setText("Analyzing image...")
        signals = _WorkSignals(self)
        self._signals = signals
        signals.result.connect(self._show_result)
        signals.error.connect(self._failed)
        path = self._path

        def work():
            from image_ai.image_analyzer import analyze
            return analyze(path, question, action)

        _start_work(signals, work)

    def _show_result(self, result: object) -> None:
        self.result.setMarkdown(str(result))
        self.status.setText("Analysis complete.")
        self.analyze_button.setEnabled(True)
        self.ocr_button.setEnabled(True)

    def _failed(self, message: str) -> None:
        self.status.setText(f"Image analysis failed: {message}")
        self.analyze_button.setEnabled(True)
        self.ocr_button.setEnabled(True)


class _CodingPage(QWidget):
    def __init__(self):
        super().__init__()
        self._signals: _WorkSignals | None = None
        self._latest_code = ""
        root = QVBoxLayout(self)
        root.setContentsMargins(32, 24, 32, 24)
        root.setSpacing(14)
        heading = QLabel("Coding assistant")
        heading.setObjectName("PageTitle")
        root.addWidget(heading)
        root.addWidget(QLabel("Generate, explain, debug, or optimize code. Generated code is never executed."))

        self.request = QTextEdit()
        self.request.setPlaceholderText("Describe the code task or paste an error...")
        self.request.setFixedHeight(76)
        root.addWidget(self.request)
        self.source = QTextEdit()
        self.source.setPlaceholderText("Optional: paste source code to explain, debug, or optimize...")
        self.source.setFixedHeight(110)
        self.source.setFont(mono_font(11))
        root.addWidget(self.source)

        options = QHBoxLayout()
        self.operation = QComboBox()
        self.operation.addItems(["Generate code", "Explain code", "Debug code", "Optimize code"])
        self.language = QComboBox()
        self.language.addItems(["python", "html", "css", "javascript", "typescript", "java", "csharp"])
        run = QPushButton("Ask coding assistant")
        run.setObjectName("Primary")
        run.clicked.connect(self.run_request)
        save = QPushButton("Save generated code")
        save.clicked.connect(self.save_code)
        options.addWidget(self.operation)
        options.addWidget(self.language)
        options.addStretch()
        options.addWidget(save)
        options.addWidget(run)
        root.addLayout(options)
        self.status = QLabel("")
        self.status.setObjectName("Muted")
        root.addWidget(self.status)
        self.output = QTextBrowser()
        self.output.setOpenExternalLinks(True)
        self.output.setObjectName("Surface")
        root.addWidget(self.output, stretch=1)
        self._run_button = run
        self._save_button = save
        self._save_button.setEnabled(False)

    def run_request(self) -> None:
        prompt = self.request.toPlainText().strip()
        source = self.source.toPlainText().strip()
        operation = self.operation.currentIndex()
        if not prompt and not source:
            self.status.setText("Enter a request or source code first.")
            return
        self._run_button.setEnabled(False)
        self._save_button.setEnabled(False)
        self.status.setText("Working with the configured AI provider...")
        signals = _WorkSignals(self)
        self._signals = signals
        signals.result.connect(self._show_result)
        signals.error.connect(self._failed)
        language = self.language.currentText()

        def work():
            from coding_ai import code_assistant
            if operation == 0:
                if not prompt:
                    raise ValueError("Describe the code you want generated.")
                return code_assistant.write_code(prompt, language)
            if operation == 1:
                return code_assistant.explain_code(source or prompt)
            if operation == 2:
                return code_assistant.debug_code(prompt, source)
            return code_assistant.optimize_code(source or prompt, language=language)

        _start_work(signals, work)

    def _show_result(self, result: object) -> None:
        if isinstance(result, dict):
            self._latest_code = str(result.get("code") or "")
            self.output.setMarkdown(f"```{result.get('language', '')}\n{self._latest_code}\n```")
            self._save_button.setEnabled(bool(self._latest_code))
        else:
            self._latest_code = ""
            self.output.setMarkdown(str(result))
        self.status.setText("Complete.")
        self._run_button.setEnabled(True)

    def _failed(self, message: str) -> None:
        self.status.setText(f"Coding request failed: {message}")
        self._run_button.setEnabled(True)
        self._save_button.setEnabled(bool(self._latest_code))

    def save_code(self) -> None:
        if not self._latest_code:
            self.status.setText("There is no generated code to save.")
            return
        extension = {
            "python": "py", "html": "html", "css": "css",
            "javascript": "js", "typescript": "ts", "java": "java",
            "csharp": "cs",
        }.get(self.language.currentText(), "txt")
        path, _ = QFileDialog.getSaveFileName(
            self, "Save generated code", f"jarvis_generated.{extension}"
        )
        if not path:
            return
        try:
            Path(path).write_text(self._latest_code, encoding="utf-8")
        except OSError as exc:
            self.status.setText(f"Could not save code: {exc}")
            return
        self.status.setText(f"Generated code saved to {path}. It was not executed.")


class _VoicePage(QWidget):
    def __init__(self, exit_voice: Callable[[], None], toggle_mute: Callable[[], None],
                 stop_speaking: Callable[[], None], replay: Callable[[], None]):
        super().__init__()
        self._avatar_layout: QVBoxLayout | None = None
        root = QVBoxLayout(self)
        root.setContentsMargins(36, 24, 36, 24)
        root.setSpacing(14)
        top = QHBoxLayout()
        brand = QLabel(f"◈  {_BRAND}  /  VOICE")
        brand.setObjectName("Accent")
        top.addWidget(brand)
        top.addStretch()
        exit_button = QPushButton("Exit voice mode")
        exit_button.clicked.connect(exit_voice)
        top.addWidget(exit_button)
        root.addLayout(top)
        root.addStretch(1)

        avatar_surface = QFrame()
        avatar_surface.setObjectName("Surface")
        avatar_surface.setMinimumHeight(340)
        self._avatar_layout = QVBoxLayout(avatar_surface)
        self._avatar_layout.setContentsMargins(18, 18, 18, 18)
        self._avatar_layout.addStretch()
        self.avatar_hint = QLabel("JARVIS is ready to listen")
        self.avatar_hint.setObjectName("Muted")
        self.avatar_hint.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self._avatar_layout.addWidget(self.avatar_hint)
        self._avatar_layout.addStretch()
        root.addWidget(avatar_surface, stretch=4)

        self.state = QLabel("HERE WITH YOU")
        self.state.setObjectName("Accent")
        self.state.setAlignment(Qt.AlignmentFlag.AlignCenter)
        root.addWidget(self.state)
        self.user_text = QLabel("Say something naturally.")
        self.user_text.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.user_text.setWordWrap(True)
        root.addWidget(self.user_text)
        self.reply_text = QLabel("I'm here with you.")
        self.reply_text.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.reply_text.setWordWrap(True)
        self.reply_text.setMaximumWidth(820)
        root.addWidget(self.reply_text, alignment=Qt.AlignmentFlag.AlignHCenter)

        controls = QHBoxLayout()
        controls.addStretch()
        mute = QPushButton("Mute microphone")
        mute.clicked.connect(toggle_mute)
        self.mute_button = mute
        stop = QPushButton("Stop speaking")
        stop.clicked.connect(stop_speaking)
        replay_button = QPushButton("Replay response")
        replay_button.clicked.connect(replay)
        replay_button.setEnabled(False)
        self.replay_button = replay_button
        for button in (mute, stop, replay_button):
            controls.addWidget(button)
        controls.addStretch()
        root.addLayout(controls)
        root.addStretch(1)

    def attach_avatar(self, avatar: QWidget) -> None:
        if self._avatar_layout is None:
            raise RuntimeError("Voice avatar container has not been initialized.")
        self.avatar_hint.hide()
        self._avatar_layout.insertWidget(1, avatar, stretch=1)

    def detach_avatar(self, avatar: QWidget) -> None:
        if self._avatar_layout is not None:
            self._avatar_layout.removeWidget(avatar)
            avatar.setParent(None)
        self.avatar_hint.show()

    def set_state(self, state: str) -> None:
        labels = {
            "LISTENING": ("I'M LISTENING...", _GREEN),
            "THINKING": ("THINKING...", _BLUE),
            "PROCESSING": ("THINKING...", _BLUE),
            "SPEAKING": ("SPEAKING...", _BLUE),
            "HAPPY": ("GLAD TO HELP", _GREEN),
            "GENERATING_IMAGE": ("CREATING YOUR IMAGE", _BLUE),
            "ANALYZING_IMAGE": ("ANALYZING IMAGE", _BLUE),
            "CODING": ("WRITING CODE", _BLUE),
            "ERROR": ("LET'S TRY AGAIN", _RED),
            "FAILED": ("LET'S TRY AGAIN", _RED),
            "MUTED": ("MICROPHONE MUTED", _MUTED),
        }
        label, color = labels.get(state.upper(), ("HERE WITH YOU", _MUTED))
        self.state.setText(label)
        self.state.setStyleSheet(f"color: {color}; font-size: 16px; font-weight: 650;")

    def set_muted(self, muted: bool) -> None:
        self.mute_button.setText("Unmute microphone" if muted else "Mute microphone")

    def set_replay_available(self, available: bool) -> None:
        self.replay_button.setEnabled(bool(available))


class ChatWorkspace(QWidget):
    """Chat-first navigation shell that reuses the existing JARVIS services."""

    def __init__(
        self,
        *,
        send_message: Callable[[str, list[str]], None],
        regenerate: Callable[[str], None],
        enter_voice: Callable[[], None],
        exit_voice: Callable[[], None],
        toggle_mute: Callable[[], None],
        stop_speaking: Callable[[], None],
        replay: Callable[[], None],
        open_providers: Callable[[], None],
        open_customization: Callable[[], None],
        open_audio: Callable[[], None],
        open_appearance: Callable[[], None],
        open_memory: Callable[[], None],
        open_plugins: Callable[[], None],
        show_classic: Callable[[], None],
        parent: QWidget | None = None,
    ):
        super().__init__(parent)
        self.setObjectName("JarvisWorkspace")
        self.setStyleSheet(_BASE_STYLE)
        self.setFont(px_font(13))
        self._send_message = send_message
        self._regenerate = regenerate
        self._enter_voice = enter_voice
        self._toggle_mute = toggle_mute
        self._current_id = conversation_history.new_conversation_id()
        self._read_only = False
        self._submitted_text = ""
        self._user_stream_id: str | None = None
        self._assistant_stream_id: str | None = None
        self._message_cards: dict[str, MessageCard] = {}
        self._attachments: list[str] = []
        self._pending_transcript: tuple[str, str, str, str] | None = None
        self._persist_timer = QTimer(self)
        self._persist_timer.setSingleShot(True)
        self._persist_timer.setInterval(500)
        self._persist_timer.timeout.connect(self.flush_pending_transcript)
        self._voice_previous_page = "chat"
        self._nav_buttons: dict[str, QPushButton] = {}
        self._open_providers = open_providers
        self._open_customization = open_customization
        self._open_audio = open_audio
        self._open_appearance = open_appearance
        self._open_memory = open_memory
        self._open_plugins = open_plugins
        self._show_classic = show_classic

        outer = QHBoxLayout(self)
        outer.setContentsMargins(0, 0, 0, 0)
        outer.setSpacing(0)
        self.sidebar = self._build_sidebar()
        outer.addWidget(self.sidebar)
        main = QVBoxLayout()
        main.setContentsMargins(0, 0, 0, 0)
        main.setSpacing(0)
        self.main_header = self._build_header()
        main.addWidget(self.main_header)
        self.pages = QStackedWidget()
        self.page_keys: dict[str, QWidget] = {}
        self.page_keys["chat"] = self._build_chat_page()
        self.page_keys["images"] = _ImageGeneratorPage()
        self.page_keys["vision"] = _VisionPage()
        self.page_keys["coding"] = _CodingPage()
        self.page_keys["voice"] = _VoicePage(exit_voice, toggle_mute, stop_speaking, replay)
        self.page_keys["settings"] = self._build_settings_page()
        self.page_keys["about"] = self._build_about_page()
        for page in self.page_keys.values():
            self.pages.addWidget(page)
        main.addWidget(self.pages, stretch=1)
        outer.addLayout(main, stretch=1)
        self._set_page("chat")
        self._refresh_history()
        self.chat_notice.setText(
            "Saved transcripts stay on this device. A new chat separates history; "
            "the connected live voice session may retain its own context."
        )

    def _build_header(self) -> QWidget:
        header = QWidget()
        header.setObjectName("WorkspaceHeader")
        header.setMinimumHeight(70)
        row = QHBoxLayout(header)
        row.setContentsMargins(30, 12, 32, 10)
        title = QLabel(_BRAND)
        title.setObjectName("Title")
        row.addWidget(title)
        badge = QLabel("AI WORKSPACE")
        badge.setObjectName("Badge")
        row.addWidget(badge)
        row.addStretch()
        self.page_heading = QLabel("New chat")
        self.page_heading.setObjectName("Muted")
        row.addWidget(self.page_heading)
        return header

    def _build_sidebar(self) -> QWidget:
        sidebar = QFrame()
        sidebar.setObjectName("Sidebar")
        sidebar.setFixedWidth(258)
        layout = QVBoxLayout(sidebar)
        layout.setContentsMargins(16, 22, 16, 18)
        layout.setSpacing(8)

        brand = QLabel("◈  JARVIS AI")
        brand.setObjectName("Title")
        layout.addWidget(brand)
        tagline = QLabel("PERSONAL AI COMPANION")
        tagline.setObjectName("Muted")
        layout.addWidget(tagline)
        new_chat = QPushButton("+   New chat")
        new_chat.setObjectName("Primary")
        new_chat.clicked.connect(self.new_chat)
        layout.addWidget(new_chat)

        self.search = QLineEdit()
        self.search.setPlaceholderText("Search conversations")
        self.search.textChanged.connect(self._refresh_history)
        layout.addWidget(self.search)
        recent = QLabel("RECENT")
        recent.setObjectName("Muted")
        recent.setObjectName("Muted")
        layout.addWidget(recent)
        self.history_layout = QVBoxLayout()
        self.history_layout.setSpacing(2)
        self.history_container = QWidget()
        self.history_container.setLayout(self.history_layout)
        history_scroll = QScrollArea()
        history_scroll.setWidgetResizable(True)
        history_scroll.setWidget(self.history_container)
        history_scroll.viewport().setStyleSheet(f"background: {_SIDEBAR}; border: none;")
        layout.addWidget(history_scroll, stretch=1)
        self.history_status = QLabel("")
        self.history_status.setObjectName("Muted")
        self.history_status.setWordWrap(True)
        layout.addWidget(self.history_status)

        for key, title in (
            ("images", "Image generator"),
            ("vision", "AI vision"),
            ("coding", "Coding assistant"),
            ("voice", "Voice assistant"),
            ("settings", "Settings"),
            ("about", "About JARVIS"),
        ):
            button = QPushButton(title)
            button.setObjectName("Nav")
            button.setCheckable(True)
            button.clicked.connect(lambda _checked=False, name=key: self._navigate(name))
            self._nav_buttons[key] = button
            layout.addWidget(button)
        classic = QPushButton("Classic HUD")
        classic.setObjectName("Nav")
        classic.clicked.connect(self._show_classic)
        layout.addWidget(classic)
        return sidebar

    def _build_chat_page(self) -> QWidget:
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(32, 22, 32, 24)
        layout.setSpacing(14)
        self.chat_notice = QLabel("")
        self.chat_notice.setObjectName("Muted")
        self.chat_notice.setWordWrap(True)
        layout.addWidget(self.chat_notice)

        self.welcome_area = QWidget()
        welcome_layout = QVBoxLayout(self.welcome_area)
        welcome_layout.setContentsMargins(4, 35, 4, 18)
        welcome_layout.addStretch()
        welcome_title = QLabel("A little help, a lot of possibility.")
        welcome_title.setObjectName("PageTitle")
        welcome_title.setAlignment(Qt.AlignmentFlag.AlignCenter)
        welcome_layout.addWidget(welcome_title)
        welcome_copy = QLabel("Ask a question, explore an idea, or choose one of your AI tools.")
        welcome_copy.setObjectName("Muted")
        welcome_copy.setAlignment(Qt.AlignmentFlag.AlignCenter)
        welcome_layout.addWidget(welcome_copy)
        suggestions = QHBoxLayout()
        suggestions.addStretch()
        for text in ("Plan my day", "Explain a difficult idea", "Help me debug code"):
            suggestion = QPushButton(text)
            suggestion.clicked.connect(
                lambda _checked=False, prompt=text: self.composer.setPlainText(prompt)
            )
            suggestions.addWidget(suggestion)
        suggestions.addStretch()
        welcome_layout.addLayout(suggestions)
        welcome_layout.addStretch()
        layout.addWidget(self.welcome_area, stretch=1)

        self.message_container = QWidget()
        self.message_container.setMaximumWidth(1080)
        self.message_layout = QVBoxLayout(self.message_container)
        self.message_layout.setContentsMargins(0, 4, 0, 4)
        self.message_layout.setSpacing(15)
        self.message_layout.addStretch()
        self.message_scroll = QScrollArea()
        self.message_scroll.setWidgetResizable(True)
        self.message_scroll.setAlignment(Qt.AlignmentFlag.AlignHCenter)
        self.message_scroll.setWidget(self.message_container)
        self.message_scroll.viewport().setStyleSheet(f"background: {_BG}; border: none;")
        self.message_scroll.hide()
        layout.addWidget(self.message_scroll, stretch=1)

        attach_row = QHBoxLayout()
        self.attachment_label = QLabel("")
        self.attachment_label.setObjectName("Muted")
        attach_row.addWidget(self.attachment_label, stretch=1)
        self.upload_image_button = QPushButton("Upload image")
        self.upload_image_button.clicked.connect(self._open_vision_upload)
        attach_row.addWidget(self.upload_image_button)
        self.attach_button = QPushButton("Attach file")
        self.attach_button.clicked.connect(self._attach_files)
        attach_row.addWidget(self.attach_button)
        layout.addLayout(attach_row)

        composer_card = QFrame()
        composer_card.setObjectName("Card")
        composer_layout = QHBoxLayout(composer_card)
        composer_layout.setContentsMargins(12, 10, 12, 10)
        composer_layout.setSpacing(9)
        self.composer = _Composer()
        self.composer.setPlaceholderText("Message JARVIS...  (Ctrl+Enter to send)")
        self.composer.setFixedHeight(76)
        self.composer.setStyleSheet("QTextEdit { border: none; background: transparent; }")
        self.composer.send_requested.connect(self.send_current_message)
        composer_layout.addWidget(self.composer, stretch=1)
        self.mic_button = QPushButton("Mute mic")
        self.mic_button.setToolTip("Toggle the live assistant microphone")
        self.mic_button.clicked.connect(self._toggle_mute)
        composer_layout.addWidget(self.mic_button)
        self.send_button = QPushButton("Send")
        self.send_button.setObjectName("Primary")
        self.send_button.clicked.connect(self.send_current_message)
        composer_layout.addWidget(self.send_button)
        layout.addWidget(composer_card)
        return page

    def _build_settings_page(self) -> QWidget:
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(32, 24, 32, 24)
        layout.setSpacing(14)
        heading = QLabel("Settings")
        heading.setObjectName("PageTitle")
        layout.addWidget(heading)
        layout.addWidget(QLabel(
            "Provider credentials stay in the existing local configuration and are not shown here."
        ))
        actions = (
            ("AI providers and model", self._open_providers),
            ("Assistant voice and preferences", self._open_customization),
            ("Microphone and audio devices", self._open_audio),
            ("Memory and privacy", self._open_memory),
            ("Plugins", self._open_plugins),
            ("Appearance", self._open_appearance),
        )
        for text, callback in actions:
            button = QPushButton(text)
            button.setMinimumHeight(44)
            button.clicked.connect(callback)
            layout.addWidget(button)
        clear = QPushButton("Clear saved chat history")
        clear.setObjectName("Danger")
        clear.clicked.connect(self.clear_history)
        layout.addWidget(clear)
        layout.addStretch(1)
        return page

    def _build_about_page(self) -> QWidget:
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(36, 28, 36, 28)
        heading = QLabel(f"About {_BRAND}")
        heading.setObjectName("PageTitle")
        layout.addWidget(heading)
        tagline = QLabel(APP_TAGLINE)
        tagline.setWordWrap(True)
        layout.addWidget(tagline)
        detail = QLabel(
            "A local-first desktop companion that connects your conversation, "
            "voice, image, vision, and coding tools to the providers you configure."
        )
        detail.setObjectName("Muted")
        detail.setWordWrap(True)
        layout.addWidget(detail)
        layout.addStretch(1)
        return page

    def _navigate(self, key: str) -> None:
        if key == "voice":
            self._enter_voice()
            return
        self._set_page(key)

    @property
    def current_page(self) -> str:
        return next(
            (name for name, page in self.page_keys.items() if self.pages.currentWidget() is page),
            "chat",
        )

    def _set_page(self, key: str) -> None:
        page = self.page_keys[key]
        self.pages.setCurrentWidget(page)
        self.page_heading.setText({
            "chat": "New chat" if not self._read_only else "Saved conversation",
            "images": "Create images",
            "vision": "Ask about an image",
            "coding": "Build with AI",
            "voice": "Voice companion",
            "settings": "Preferences",
            "about": APP_TAGLINE,
        }.get(key, ""))
        voice = key == "voice"
        self.sidebar.setVisible(not voice)
        self.main_header.setVisible(not voice)
        for nav_key, button in self._nav_buttons.items():
            button.setChecked(nav_key == key)

    def new_chat(self) -> None:
        self.flush_pending_transcript()
        self._current_id = conversation_history.new_conversation_id()
        self._read_only = False
        self._submitted_text = ""
        self._user_stream_id = None
        self._assistant_stream_id = None
        self._message_cards.clear()
        self._clear_messages()
        self.chat_notice.setText(
            "Saved transcripts stay on this device. A new chat separates history; "
            "the connected live voice session may retain its own context."
        )
        self.composer.setEnabled(True)
        self.send_button.setEnabled(True)
        self.attach_button.setEnabled(True)
        self.composer.setPlaceholderText("Message JARVIS...  (Ctrl+Enter to send)")
        self._attachments.clear()
        self._update_attachment_label()
        self._set_page("chat")
        self._refresh_history()

    def _clear_messages(self) -> None:
        while self.message_layout.count():
            item = self.message_layout.takeAt(0)
            widget = item.widget()
            if widget is not None:
                widget.setParent(None)
                widget.deleteLater()
        self.message_layout.addStretch()
        self.message_scroll.hide()
        self.welcome_area.show()

    def _append_card(self, role: str, content: str, message_id: str | None = None) -> MessageCard:
        if message_id and message_id in self._message_cards:
            card = self._message_cards[message_id]
            card.update_content(content)
            QTimer.singleShot(0, self._scroll_to_bottom)
            return card
        self.welcome_area.hide()
        self.message_scroll.show()
        if self.message_layout.count():
            self.message_layout.takeAt(self.message_layout.count() - 1)
        card = MessageCard(
            role,
            content,
            regenerate=(lambda prompt=self._last_user_prompt(): self._regenerate(prompt))
            if role == "assistant" else None,
        )
        self.message_layout.addWidget(card)
        self.message_layout.addStretch()
        if message_id:
            self._message_cards[message_id] = card
        QTimer.singleShot(0, self._scroll_to_bottom)
        return card

    def _scroll_to_bottom(self) -> None:
        self.message_scroll.verticalScrollBar().setValue(
            self.message_scroll.verticalScrollBar().maximum()
        )

    def _last_user_prompt(self) -> str:
        try:
            conversation = conversation_history.get_conversation(self._current_id) or {}
        except (OSError, ValueError):
            return ""
        for message in reversed(conversation.get("messages", [])):
            if message.get("role") == "user":
                return str(message.get("content") or "")
        return ""

    def send_current_message(self) -> None:
        text = self.composer.toPlainText().strip()
        if not text and not self._attachments:
            return
        if self._read_only:
            self.chat_notice.setText("Saved conversations are read-only. Select New chat to start a live conversation.")
            return
        display_text = text or "Please review the attached file."
        if self._attachments:
            names = ", ".join(Path(path).name for path in self._attachments)
            display_text = f"{display_text}\n\n_Attached: {names}_"
        self.composer.clear()
        attachments = list(self._attachments)
        self._attachments.clear()
        self._update_attachment_label()
        message_id = uuid.uuid4().hex
        self._submitted_text = text or "Please review the attached file."
        self._user_stream_id = None
        self._assistant_stream_id = None
        self._append_card("user", display_text, message_id)
        self._persist(message_id, "user", display_text)
        self._send_message(text or "Please review the attached file.", attachments)

    def _attach_files(self) -> None:
        path, _ = QFileDialog.getOpenFileName(
            self,
            "Attach files",
            "",
            "All files (*);;Images (*.png *.jpg *.jpeg *.webp *.bmp *.gif *.tiff);;Documents (*.pdf *.docx *.txt *.py *.md)",
        )
        if not path:
            return
        self._attachments = [path]
        self._update_attachment_label()

    def _open_vision_upload(self) -> None:
        self._set_page("vision")
        page = self.page_keys["vision"]
        if isinstance(page, _VisionPage):
            page.choose_image()

    def _update_attachment_label(self) -> None:
        names = [Path(path).name for path in self._attachments]
        self.attachment_label.setText(
            "Attached: " + ", ".join(names) if names else "Files you attach are available to the assistant."
        )

    def _persist(self, message_id: str, role: str, content: str) -> None:
        self._persist_message_for_conversation(
            self._current_id, message_id, role, content
        )

    def flush_pending_transcript(self) -> None:
        self._persist_timer.stop()
        pending, self._pending_transcript = self._pending_transcript, None
        if pending is not None:
            conversation_id, message_id, role, content = pending
            self._persist_message_for_conversation(
                conversation_id, message_id, role, content
            )

    def _persist_message_for_conversation(
        self, conversation_id: str, message_id: str, role: str, content: str
    ) -> None:
        try:
            conversation_history.upsert_message(
                conversation_id, role, content, message_id
            )
        except (OSError, ValueError) as exc:
            self.history_status.setText(f"Could not save this conversation: {exc}")
        else:
            self._refresh_history()

    def _queue_transcript_persist(
        self, role: str, message_id: str, content: str
    ) -> None:
        self._pending_transcript = (
            self._current_id, message_id, role, content
        )
        self._persist_timer.start()

    def receive_transcript(self, speaker: str, text: str) -> None:
        role = "user" if speaker.lower() in {"you", "user"} else "assistant"
        content = str(text or "").strip()
        if not content:
            return
        if self._pending_transcript and self._pending_transcript[2] != role:
            self.flush_pending_transcript()
        if self._read_only:
            self.flush_pending_transcript()
            self._current_id = conversation_history.new_conversation_id()
            self._read_only = False
            self._clear_messages()
            self._message_cards.clear()
            self.chat_notice.setText("")
            self.composer.setEnabled(True)
            self.send_button.setEnabled(True)
            self.attach_button.setEnabled(True)
            self.composer.setPlaceholderText("Message JARVIS...  (Ctrl+Enter to send)")
        if role == "user":
            if content == self._submitted_text:
                self._submitted_text = ""
                return
            if self._user_stream_id is None:
                self._user_stream_id = uuid.uuid4().hex
                self._assistant_stream_id = None
            message_id = self._user_stream_id
        else:
            self._user_stream_id = None
            if self._assistant_stream_id is None:
                self._assistant_stream_id = uuid.uuid4().hex
            message_id = self._assistant_stream_id
        self._append_card(role, content, message_id)
        self._queue_transcript_persist(role, message_id, content)

    def _refresh_history(self, _query: str | None = None) -> None:
        while self.history_layout.count():
            item = self.history_layout.takeAt(0)
            widget = item.widget()
            if widget is not None:
                widget.setParent(None)
                widget.deleteLater()
        try:
            conversations = conversation_history.list_conversations()
        except (OSError, ValueError) as exc:
            self.history_status.setText(f"Could not read chat history: {exc}")
            return
        query = self.search.text().strip().casefold()
        matches = []
        for item in conversations:
            title_matches = query in str(item.get("title", "")).casefold()
            if not query or title_matches:
                matches.append(item)
                continue
            try:
                conversation = conversation_history.get_conversation(item["id"]) or {}
            except (OSError, ValueError) as exc:
                self.history_status.setText(f"Could not search chat history: {exc}")
                return
            if any(
                query in str(message.get("content", "")).casefold()
                for message in conversation.get("messages", [])
            ):
                matches.append(item)
        if not matches:
            label = QLabel("No matching conversations")
            label.setObjectName("Muted")
            label.setWordWrap(True)
            self.history_layout.addWidget(label)
        else:
            for item in matches[:40]:
                button = QPushButton(str(item.get("title") or "Conversation")[:34])
                button.setObjectName("History")
                button.setToolTip(str(item.get("title") or "Conversation"))
                button.clicked.connect(
                    lambda _checked=False, conversation_id=item["id"]:
                    self.load_conversation(conversation_id)
                )
                self.history_layout.addWidget(button)
        self.history_layout.addStretch()
        if not self.history_status.text().startswith("Could not"):
            self.history_status.setText("")

    def load_conversation(self, conversation_id: str) -> None:
        self.flush_pending_transcript()
        try:
            conversation = conversation_history.get_conversation(conversation_id)
        except (OSError, ValueError) as exc:
            self.history_status.setText(f"Could not load conversation: {exc}")
            return
        if conversation is None:
            self.history_status.setText("That conversation is no longer available.")
            self._refresh_history()
            return
        self._current_id = conversation_id
        self._read_only = True
        self._submitted_text = ""
        self._user_stream_id = None
        self._assistant_stream_id = None
        self._message_cards.clear()
        self._clear_messages()
        for message in conversation.get("messages", []):
            role = str(message.get("role") or "")
            content = str(message.get("content") or "")
            message_id = str(message.get("message_id") or uuid.uuid4().hex)
            if role in {"user", "assistant"}:
                self._append_card(role, content, message_id)
        self.chat_notice.setText(
            "Saved transcript · read-only. Start a new chat to send a live request."
        )
        self.composer.clear()
        self.composer.setEnabled(False)
        self.send_button.setEnabled(False)
        self.attach_button.setEnabled(False)
        self.composer.setPlaceholderText("Saved conversations are read-only.")
        self._set_page("chat")

    def clear_history(self) -> None:
        answer = QMessageBox.question(
            self,
            "Clear chat history",
            "Permanently delete all saved chat transcripts from this device?",
            QMessageBox.StandardButton.Yes | QMessageBox.StandardButton.No,
            QMessageBox.StandardButton.No,
        )
        if answer != QMessageBox.StandardButton.Yes:
            return
        self.flush_pending_transcript()
        try:
            conversation_history.clear_history()
        except (OSError, ValueError) as exc:
            self.history_status.setText(f"Could not clear chat history: {exc}")
            return
        self.new_chat()
        self.history_status.setText("Saved chat history cleared.")

    def enter_voice_mode(self) -> None:
        self.flush_pending_transcript()
        self._voice_previous_page = "chat" if self._read_only else self.current_page
        if self._read_only:
            self._current_id = conversation_history.new_conversation_id()
            self._read_only = False
            self._clear_messages()
            self._message_cards.clear()
            self.chat_notice.setText(
                "Saved transcripts stay on this device. A new chat separates history; "
                "the connected live voice session may retain its own context."
            )
            self.composer.setEnabled(True)
            self.send_button.setEnabled(True)
            self.attach_button.setEnabled(True)
            self.composer.setPlaceholderText("Message JARVIS...  (Ctrl+Enter to send)")
        self._set_page("voice")

    def exit_voice_mode(self) -> None:
        self._set_page(self._voice_previous_page)

    def attach_voice_widget(self, widget: QWidget) -> None:
        page = self.page_keys["voice"]
        if isinstance(page, _VoicePage):
            page.attach_avatar(widget)

    def detach_voice_widget(self, widget: QWidget) -> None:
        page = self.page_keys["voice"]
        if isinstance(page, _VoicePage):
            page.detach_avatar(widget)

    def set_voice_state(self, state: str) -> None:
        page = self.page_keys["voice"]
        if isinstance(page, _VoicePage):
            page.set_state(state)

    def set_voice_muted(self, muted: bool) -> None:
        self.mic_button.setText("Unmute mic" if muted else "Mute mic")
        page = self.page_keys["voice"]
        if isinstance(page, _VoicePage):
            page.set_muted(muted)

    def set_replay_available(self, available: bool) -> None:
        page = self.page_keys["voice"]
        if isinstance(page, _VoicePage):
            page.set_replay_available(available)

    def set_voice_transcript(self, speaker: str, text: str) -> None:
        page = self.page_keys["voice"]
        if not isinstance(page, _VoicePage):
            return
        if speaker.lower() in {"you", "user"}:
            page.user_text.setText(text)
        else:
            page.reply_text.setText(text)
