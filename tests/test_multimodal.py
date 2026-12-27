import tempfile
import unittest
import base64
import io
import os
from pathlib import Path
from types import SimpleNamespace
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

    def test_chat_uses_free_gemini_tier_and_normalizes_builtin_provider(self):
        reply = SimpleNamespace(text="Hello")
        with patch(
            "core.ai_engine.gemini.call",
            return_value=(reply, "gemini-3.5-flash-lite"),
        ) as call:
            AIEngine(default_provider="gemini").chat("Hello")

        self.assertEqual(call.call_args.kwargs["tier"], "free_text")
        self.assertEqual(call.call_args.kwargs["provider"], "")

    def test_gemini_call_reports_the_supported_fallback_model_used(self):
        from core import gemini

        response = SimpleNamespace(text="Reply")
        client = Mock()
        client.models.generate_content.return_value = response
        with (
            patch("core.gemini.api_key", return_value="test-only-key"),
            patch("core.gemini._provider_rungs", return_value=()),
            patch("core.gemini.usable_rungs", return_value=["gemini-3.6-flash"]),
            patch("core.gemini.client", return_value=client),
        ):
            result = gemini.call(
                "hello",
                tier=gemini.FREE_TEXT,
                return_model=True,
            )

        self.assertEqual(result, (response, "gemini-3.6-flash"))
        client.models.generate_content.assert_called_once_with(
            model="gemini-3.6-flash",
            contents="hello",
        )

    def test_chat_prompt_preserves_english_tamil_tanglish_and_mixed_input(self):
        reply = SimpleNamespace(text="Response")
        with patch(
            "core.ai_engine.gemini.call",
            return_value=(reply, "gemini-3.5-flash-lite"),
        ) as call:
            for message in (
                "Good morning",
                "வணக்கம்",
                "enna panra?",
                "Hey, saptiya?",
            ):
                AIEngine().complete(message, language="en")
                prompt = call.call_args.args[0]
                self.assertIn(message, prompt)
                self.assertIn("English, Tamil, Tanglish", prompt)
                self.assertIn("Do not force a language preference", prompt)

    def test_free_text_tier_does_not_add_optional_provider_rungs(self):
        from core import gemini

        with patch("core.gemini._provider_settings", return_value=("custom", True)):
            self.assertEqual(gemini._provider_rungs(gemini.FREE_TEXT), ())

    def test_gemini_api_key_environment_variable_precedes_saved_setting(self):
        from memory import config_manager

        with (
            patch.dict(os.environ, {"GOOGLE_API_KEY": "environment-key"}),
            patch.object(
                config_manager,
                "load_api_keys",
                return_value={"gemini_api_key": "saved-key"},
            ),
        ):
            self.assertEqual(config_manager.get_gemini_key(), "environment-key")

    def test_core_gemini_key_loader_uses_shared_environment_setting(self):
        from core import gemini
        from memory import config_manager

        original = gemini._cached_key
        gemini._cached_key = None
        try:
            with (
                patch.object(
                    config_manager,
                    "get_gemini_key",
                    return_value="environment-key",
                ),
                patch.object(gemini, "_KEY_FILE") as key_file,
            ):
                self.assertEqual(gemini.api_key(refresh=True), "environment-key")
                key_file.read_text.assert_not_called()
        finally:
            gemini._cached_key = original

    def test_gemini_environment_provider_selects_builtin_engine(self):
        from config import get_ai_provider

        with patch.dict(os.environ, {"JARVIS_AI_PROVIDER": "gemini"}):
            self.assertEqual(get_ai_provider(), "")
            self.assertEqual(AIEngine().default_provider, "")

    def test_image_provider_defaults_to_local_without_api_credentials(self):
        from config import get_image_config

        with (
            patch.dict(os.environ, {"JARVIS_IMAGE_PROVIDER": ""}),
            patch("config.get_config", return_value={}),
        ):
            self.assertEqual(get_image_config()["provider"], "automatic1111")

    def test_provider_health_checks_model_catalog_without_returning_key(self):
        from backend import provider_health as health

        response = Mock(status_code=200)
        response.is_success = True
        response.json.return_value = {
            "models": [
                {
                    "name": "models/gemini-3.5-flash-lite",
                    "supportedGenerationMethods": ["generateContent"],
                },
                {
                    "name": "models/gemini-nano-banana-3",
                    "supportedGenerationMethods": ["generateContent"],
                },
            ]
        }
        image_config = {
            "provider": "automatic1111",
            "automatic1111_url": "http://127.0.0.1:7860",
        }
        with (
            patch("core.gemini.api_key", return_value="test-only-key"),
            patch.object(health, "get_image_config", return_value=image_config),
            patch.object(health.httpx, "get", return_value=response) as get,
        ):
            result = health.provider_health()

        self.assertEqual(result["chat"]["status"], "available")
        self.assertEqual(result["chat"]["free_text_models"], ["gemini-3.5-flash-lite"])
        self.assertEqual(result["image"]["status"], "available")
        self.assertNotIn("test-only-key", repr(result))
        self.assertEqual(
            get.call_args_list[0].kwargs["headers"],
            {"x-goog-api-key": "test-only-key"},
        )

    def test_provider_health_reports_invalid_or_unavailable_gemini(self):
        from backend import provider_health as health

        image_config = {
            "provider": "automatic1111",
            "automatic1111_url": "http://127.0.0.1:7860",
        }
        for status_code, expected in (
            (401, "invalid_credentials"),
            (503, "unavailable"),
        ):
            response = Mock(status_code=status_code, is_success=False)
            with (
                self.subTest(status_code=status_code),
                patch("core.gemini.api_key", return_value="test-only-key"),
                patch.object(health, "get_image_config", return_value=image_config),
                patch.object(health.httpx, "get", return_value=response),
            ):
                result = health.provider_health()
            self.assertEqual(result["chat"]["status"], expected)
            self.assertEqual(result["chat"]["free_text_models"], [])

    def test_image_history_defaults_and_image_provider_config_are_local(self):
        from config import get_image_config
        cfg = get_image_config()
        self.assertIn(cfg["provider"], ("gemini", "openai", "stability", "automatic1111"))

    def test_gemini_image_provider_uses_current_image_generation_response(self):
        from image_ai.image_generator import GEMINI_IMAGE_MODEL, _gemini_generate

        image_bytes = b"generated-image"
        response = SimpleNamespace(
            candidates=[
                SimpleNamespace(
                    content=SimpleNamespace(
                        parts=[
                            SimpleNamespace(
                                inline_data=SimpleNamespace(data=image_bytes)
                            )
                        ]
                    )
                )
            ]
        )
        with patch("google.genai.Client") as client_factory:
            client_factory.return_value.models.generate_content.return_value = response
            result = _gemini_generate(
                "a blue robot",
                1024,
                1024,
                {"gemini_api_key": "test-key"},
            )

        self.assertEqual(result, image_bytes)
        self.assertEqual(
            client_factory.return_value.models.generate_content.call_args.kwargs["model"],
            GEMINI_IMAGE_MODEL,
        )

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

    def test_image_generation_validates_and_persists_a_real_png(self):
        from image_ai.image_generator import generate

        png = io.BytesIO()
        PILImage.new("RGB", (24, 16), "#00d4ff").save(png, format="PNG")
        with tempfile.TemporaryDirectory() as output_dir:
            cfg = {
                "provider": "automatic1111",
                "automatic1111_url": "http://127.0.0.1:7860",
                "output_dir": output_dir,
                "daily_limit": 20,
            }
            with (
                patch("image_ai.image_generator.get_image_config", return_value=cfg),
                patch("image_ai.image_generator.count_today", return_value=0),
                patch(
                    "image_ai.image_generator._automatic1111_generate",
                    return_value=png.getvalue(),
                ) as provider,
            ):
                item = generate(
                    "A detailed blue robot",
                    style="cinematic",
                    aspect_ratio="16:9",
                    resolution="high",
                    owner_id="00000000000000000000000000000001",
                    image_id="image-test",
                    record_history=False,
                )

            self.assertEqual(provider.call_args.args[1:3], (2048, 1152))
            self.assertEqual(item["id"], "image-test")
            self.assertEqual(item["status"], "completed")
            self.assertEqual(item["aspect_ratio"], "16:9")
            with PILImage.open(item["path"]) as generated:
                self.assertEqual(generated.size, (24, 16))

    def test_image_generation_rejects_invalid_provider_bytes_and_paid_high_resolution(self):
        from image_ai.image_generator import ImageGenerationError, generate

        with tempfile.TemporaryDirectory() as output_dir:
            config = {
                "provider": "automatic1111",
                "automatic1111_url": "http://127.0.0.1:7860",
                "output_dir": output_dir,
                "daily_limit": 20,
            }
            with (
                patch("image_ai.image_generator.get_image_config", return_value=config),
                patch("image_ai.image_generator.count_today", return_value=0),
                patch(
                    "image_ai.image_generator._automatic1111_generate",
                    return_value=b"not-an-image",
                ),
            ):
                with self.assertRaisesRegex(
                    ImageGenerationError, "not a valid supported image"
                ):
                    generate("A test image", record_history=False)

            paid_config = {**config, "provider": "openai"}
            with (
                patch("image_ai.image_generator.get_image_config", return_value=paid_config),
                patch("image_ai.image_generator.count_today", return_value=0),
            ):
                with self.assertRaisesRegex(
                    ImageGenerationError, "only by the local Automatic1111"
                ):
                    generate("A test image", resolution="high", record_history=False)

    def test_automatic1111_timeout_reports_provider_failure_without_success(self):
        import httpx
        from image_ai.image_generator import ImageGenerationError, generate

        with tempfile.TemporaryDirectory() as output_dir:
            cfg = {
                "provider": "automatic1111",
                "automatic1111_url": "http://127.0.0.1:7860",
                "output_dir": output_dir,
                "daily_limit": 20,
            }
            with (
                patch("image_ai.image_generator.get_image_config", return_value=cfg),
                patch("image_ai.image_generator.count_today", return_value=0),
                patch(
                    "image_ai.image_generator._automatic1111_generate",
                    side_effect=httpx.ReadTimeout("timed out"),
                ),
            ):
                with self.assertRaisesRegex(ImageGenerationError, "timed out"):
                    generate("A test image", record_history=False)


if __name__ == "__main__":
    unittest.main()
