import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

from PyQt6.QtWidgets import QApplication, QPushButton

from gui.chat_workspace import ChatWorkspace
from memory import conversation_history


class ChatWorkspaceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QApplication.instance() or QApplication([])

    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.history_path = Path(self.temp_dir.name) / "conversations.json"
        self.path_patch = patch.object(conversation_history, "HISTORY_PATH", self.history_path)
        self.path_patch.start()
        self.sent = []
        self.enter_voice = Mock()
        self.workspace = ChatWorkspace(
            send_message=lambda text, files: self.sent.append((text, files)),
            regenerate=Mock(),
            enter_voice=self.enter_voice,
            exit_voice=Mock(),
            toggle_mute=Mock(),
            stop_speaking=Mock(),
            replay=Mock(),
            open_providers=Mock(),
            open_customization=Mock(),
            open_audio=Mock(),
            open_appearance=Mock(),
            open_memory=Mock(),
            open_plugins=Mock(),
            show_classic=Mock(),
        )

    def tearDown(self):
        self.workspace.close()
        self.workspace.deleteLater()
        self.path_patch.stop()
        self.temp_dir.cleanup()

    def test_chat_send_and_streaming_transcript_persist_once(self):
        self.workspace.composer.setPlainText("Explain this result")
        self.workspace.send_current_message()
        conversation_id = self.workspace._current_id
        self.assertEqual(self.sent, [("Explain this result", [])])

        self.workspace.receive_transcript("you", "Explain this result")
        self.workspace.receive_transcript("assistant", "The result is")
        self.workspace.receive_transcript("assistant", "The result is 42.")
        self.workspace.flush_pending_transcript()
        saved = conversation_history.get_conversation(conversation_id)
        self.assertEqual([message["role"] for message in saved["messages"]],
                         ["user", "assistant"])
        self.assertEqual(saved["messages"][1]["content"], "The result is 42.")

    def test_history_search_load_and_new_chat_are_read_only_then_live(self):
        conversation_history.append_message("saved-chat", "user", "Find my notes")
        conversation_history.append_message("saved-chat", "assistant", "Your note says blue.")
        self.workspace._refresh_history()
        self.workspace.search.setText("blue")
        rows = self.workspace.history_container.findChildren(QPushButton)
        self.assertEqual([button.text() for button in rows], ["Find my notes"])

        self.workspace.load_conversation("saved-chat")
        self.assertFalse(self.workspace.composer.isEnabled())
        self.assertIn("read-only", self.workspace.chat_notice.text())
        self.workspace.new_chat()
        self.assertTrue(self.workspace.composer.isEnabled())
        self.assertEqual(self.workspace.current_page, "chat")

    def test_voice_navigation_calls_live_mode_handler(self):
        self.workspace._nav_buttons["voice"].click()
        self.enter_voice.assert_called_once_with()

        self.workspace.enter_voice_mode()
        self.assertEqual(self.workspace.current_page, "voice")
        self.workspace.set_voice_state("LISTENING")
        self.assertEqual(self.workspace.page_keys["voice"].state.text(), "I'M LISTENING...")
        self.workspace.exit_voice_mode()
        self.assertEqual(self.workspace.current_page, "chat")

    def test_multimodal_pages_validate_inputs_before_work(self):
        self.workspace._nav_buttons["images"].click()
        images = self.workspace.page_keys["images"]
        self.assertEqual(self.workspace.current_page, "images")
        images.generate()
        self.assertIn("Enter a prompt", images.status.text())

        self.workspace._nav_buttons["vision"].click()
        vision = self.workspace.page_keys["vision"]
        self.assertEqual(self.workspace.current_page, "vision")
        vision.analyze("qa")
        self.assertIn("Choose an image", vision.status.text())

        self.workspace._nav_buttons["coding"].click()
        coding = self.workspace.page_keys["coding"]
        self.assertEqual(self.workspace.current_page, "coding")
        coding.run_request()
        self.assertIn("Enter a request", coding.status.text())


if __name__ == "__main__":
    unittest.main()
