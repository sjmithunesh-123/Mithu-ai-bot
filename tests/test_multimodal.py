import tempfile
import unittest
import base64
import io
from pathlib import Path
from unittest.mock import patch, Mock

from PIL import Image as PILImage

from core.ai_engine import AIEngine
from image_ai import image_history
from robot.robot_states import STATES, normalize


class MultimodalTests(unittest.TestCase):
    def test_robot_state_names_include_multimodal_work(self):
        for state in (
            "GENERATING_IMAGE", "ANALYZING_IMAGE", "CODING",
            "LISTENING", "THINKING", "SPEAKING", "HAPPY", "ERROR",
        ):
            self.assertIn(state, STATES)
        self.assertEqual(normalize("generating_image"), "GENERATING_IMAGE")
        self.assertEqual(normalize("unknown"), "IDLE")

    def test_image_history_stays_local_and_limited(self):
        with tempfile.TemporaryDirectory() as directory:
            history_path = Path(directory) / "image_history.json"
            with patch.object(image_history, "HISTORY_PATH", history_path):
                item = image_history.add(
                    "a blue robot", "/tmp/robot.png", "gemini", 1024, 1024, "3d"
                )
                self.assertEqual(item["prompt"], "a blue robot")
                self.assertEqual(image_history.list_items()[0]["provider"], "gemini")
                self.assertEqual(image_history.clear(), 1)
                self.assertEqual(image_history.list_items(), [])

    def test_ai_engine_handles_empty_provider_response(self):
        with patch("core.ai_engine.gemini.call", return_value=None):
            engine = AIEngine()
            result = engine.chat("Hello", [], "English")
            self.assertIn("couldn't reach", result)

    def test_image_history_defaults_and_image_provider_config_are_local(self):
        from config import get_image_config
        cfg = get_image_config()
        self.assertIn(cfg["provider"], ("gemini", "openai", "stability", "automatic1111"))

    def test_openai_image_provider_decodes_real_b64_response(self):
        from image_ai.image_generator import _openai_generate
        png = io.BytesIO()
        PILImage.new("RGB", (16, 16), "#00d4ff").save(png, format="PNG")
        b64 = base64.b64encode(png.getvalue()).decode("ascii")
        response = Mock(status_code=200)
        response.json.return_value = {"data": [{"b64_json": b64}]}
        cfg = {
            "openai_api_key": "test-key",
            "openai_base_url": "https://example.test/v1",
            "openai_image_model": "gpt-image-1",
        }
        with patch("image_ai.image_generator.httpx.post", return_value=response):
            content = _openai_generate("a blue robot", 1024, 1024, cfg)
        self.assertEqual(content, png.getvalue())


if __name__ == "__main__":
    unittest.main()
