import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from memory import conversation_history


class ConversationHistoryTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.history_path = Path(self.temp_dir.name) / "conversations.json"
        self.path_patch = patch.object(conversation_history, "HISTORY_PATH", self.history_path)
        self.path_patch.start()

    def tearDown(self):
        self.path_patch.stop()
        self.temp_dir.cleanup()

    def test_saves_and_deletes_a_conversation(self):
        conversation_history.append_message("session-1", "user", "Help me debug this")
        conversation_history.append_message("session-1", "assistant", "Share the error output.")

        saved = conversation_history.get_conversation("session-1")
        self.assertEqual(saved["title"], "Help me debug this")
        self.assertEqual([message["role"] for message in saved["messages"]],
                         ["user", "assistant"])
        self.assertEqual(conversation_history.list_conversations()[0]["message_count"], 2)

        self.assertTrue(conversation_history.delete_conversation("session-1"))
        self.assertIsNone(conversation_history.get_conversation("session-1"))
        self.assertFalse(conversation_history.delete_conversation("session-1"))

    def test_clear_history_and_retention_limit(self):
        for index in range(conversation_history.SESSION_LIMIT + 1):
            conversation_history.append_message(f"session-{index}", "user", str(index))

        sessions = conversation_history.list_conversations()
        self.assertEqual(len(sessions), conversation_history.SESSION_LIMIT)
        retained_ids = {session["id"] for session in sessions}
        self.assertNotIn("session-0", retained_ids)
        self.assertIn(f"session-{conversation_history.SESSION_LIMIT}", retained_ids)

        self.assertEqual(conversation_history.clear_history(), conversation_history.SESSION_LIMIT)
        self.assertEqual(conversation_history.list_conversations(), [])

    def test_rejects_invalid_roles_without_writing(self):
        with self.assertRaises(ValueError):
            conversation_history.append_message("session-1", "system", "unexpected")
        self.assertFalse(self.history_path.exists())

    def test_upserts_live_transcript_chunks_without_duplicate_messages(self):
        conversation_history.upsert_message(
            "session-1", "user", "What's", "message-0"
        )
        conversation_history.upsert_message(
            "session-1", "user", "What's the weather today?", "message-0"
        )
        conversation_history.upsert_message(
            "session-1", "assistant", "The answer is", "message-1"
        )
        conversation_history.upsert_message(
            "session-1", "assistant", "The answer is 42.", "message-1"
        )

        saved = conversation_history.get_conversation("session-1")
        self.assertEqual(len(saved["messages"]), 2)
        self.assertEqual(saved["title"], "What's the weather today?")
        self.assertEqual(saved["messages"][1]["message_id"], "message-1")
        self.assertEqual(saved["messages"][1]["content"], "The answer is 42.")

    def test_replaces_latest_assistant_reply_without_adding_a_turn(self):
        conversation_history.append_message("session-1", "user", "Explain this")
        conversation_history.append_message("session-1", "assistant", "First answer")

        self.assertTrue(
            conversation_history.replace_last_assistant(
                "session-1", "Updated answer", expected_content="First answer"
            )
        )
        saved = conversation_history.get_conversation("session-1")
        self.assertEqual(len(saved["messages"]), 2)
        self.assertEqual(saved["messages"][-1]["content"], "Updated answer")
        self.assertFalse(
            conversation_history.replace_last_assistant(
                "missing", "Reply", expected_content="First answer"
            )
        )


if __name__ == "__main__":
    unittest.main()
