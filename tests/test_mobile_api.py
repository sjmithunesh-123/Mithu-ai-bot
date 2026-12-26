import tempfile
import unittest
from io import BytesIO
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient

from backend import api_server
from memory import conversation_history


class MobileApiTests(unittest.TestCase):
    TOKEN = "test-token-for-mobile-api-tests-32-chars"

    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.history_path = Path(self.temp_dir.name) / "conversations.json"
        self.history_patch = patch.object(
            conversation_history, "HISTORY_PATH", self.history_path
        )
        self.history_patch.start()
        self.token_patch = patch.dict(
            "os.environ", {"JARVIS_BACKEND_TOKEN": self.TOKEN}
        )
        self.token_patch.start()
        self.client = TestClient(api_server.app)
        self.headers = {"X-Jarvis-Token": self.TOKEN}

    def tearDown(self):
        self.token_patch.stop()
        self.history_patch.stop()
        self.temp_dir.cleanup()

    def test_backend_requires_configured_token(self):
        with patch.dict("os.environ", {}, clear=True):
            response = self.client.get("/v1/history")
        self.assertEqual(response.status_code, 503)

        response = self.client.get(
            "/v1/history", headers={"X-Jarvis-Token": "wrong-token"}
        )
        self.assertEqual(response.status_code, 401)

    def test_chat_history_and_regeneration_share_desktop_storage(self):
        with patch.object(api_server.engine, "chat", side_effect=["First", "Second"]):
            response = self.client.post(
                "/v1/chat",
                headers=self.headers,
                json={"message": "Explain this", "language": "en"},
            )
            self.assertEqual(response.status_code, 200)
            conversation_id = response.json()["conversation_id"]

            response = self.client.post(
                "/v1/chat/regenerate",
                headers=self.headers,
                json={
                    "message": "Explain this",
                    "language": "en",
                    "conversation_id": conversation_id,
                },
            )

        self.assertEqual(response.status_code, 200)
        saved = self.client.get(
            f"/v1/history/{conversation_id}", headers=self.headers
        ).json()
        self.assertEqual(
            [item["content"] for item in saved["messages"]],
            ["Explain this", "Second"],
        )
        self.assertEqual(len(self.client.get("/v1/history", headers=self.headers).json()["conversations"]), 1)

    def test_settings_never_return_provider_credentials(self):
        with patch(
            "memory.config_manager.load_api_keys",
            return_value={
                "mobile_language": "ta",
                "gemini_api_key": "must-not-leak",
            },
        ):
            response = self.client.get("/v1/settings", headers=self.headers)

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["language"], "ta")
        self.assertNotIn("gemini_api_key", response.json())

    def test_mobile_file_analysis_does_not_execute_uploaded_code(self):
        with patch(
            "actions.file_processor.file_processor",
            return_value="Explanation",
        ) as process_file:
            response = self.client.post(
                "/v1/files/analyze",
                headers=self.headers,
                data={"question": "What does this code do?", "language": "en"},
                files={"file": ("sample.py", b"print('not executed')", "text/x-python")},
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["result"], "Explanation")
        parameters = process_file.call_args.args[0]
        self.assertEqual(parameters["action"], "custom")
        self.assertNotEqual(parameters["action"], "run")
        response = self.client.post(
            "/v1/chat/regenerate",
            headers=self.headers,
            json={
                "message": "Analyze attached file sample.py. User question: What does this code do?",
                "conversation_id": response.json()["conversation_id"],
                "language": "en",
            },
        )
        self.assertEqual(response.status_code, 409)

    def test_image_download_is_limited_to_the_configured_image_directory(self):
        image_root = Path(self.temp_dir.name) / "generated"
        image_root.mkdir()
        outside = Path(self.temp_dir.name) / "private.txt"
        outside.write_text("not an image", encoding="utf-8")
        with (
            patch("image_ai.image_generator.image_output_dir", return_value=image_root),
            patch("image_ai.image_history.get", return_value={"path": str(outside)}),
        ):
            response = self.client.get(
                "/v1/images/safe-id/file", headers=self.headers
            )

        self.assertEqual(response.status_code, 404)

    def test_image_analysis_keeps_query_parameter_compatibility(self):
        from PIL import Image

        image_bytes = BytesIO()
        Image.new("RGB", (1, 1)).save(image_bytes, format="PNG")
        with patch(
            "image_ai.image_analyzer.analyze", return_value="Visible text"
        ) as analyze:
            response = self.client.post(
                "/v1/image/analyze?action=ocr&question=Read%20the%20label",
                headers=self.headers,
                files={"file": ("photo.png", image_bytes.getvalue(), "image/png")},
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["result"], "Visible text")
        self.assertEqual(analyze.call_args.kwargs["action"], "ocr")
        self.assertEqual(analyze.call_args.kwargs["question"], "Read the label")

    def test_uploads_are_size_limited(self):
        with patch.object(api_server, "MAX_UPLOAD_BYTES", 3):
            response = self.client.post(
                "/v1/image/analyze",
                headers=self.headers,
                files={"file": ("photo.png", b"1234", "image/png")},
            )
        self.assertEqual(response.status_code, 413)


if __name__ == "__main__":
    unittest.main()
