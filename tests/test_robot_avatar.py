import unittest
from unittest.mock import patch

from PyQt6.QtGui import QColor, QImage, QPainter

from core.robot_avatar import RobotCompanion
from memory import config_manager


class RobotCompanionTests(unittest.TestCase):
    def test_new_hud_defaults_to_robot_and_keeps_saved_centres(self):
        with patch.object(config_manager, "load_api_keys", return_value={}):
            self.assertEqual(config_manager.get_hud_style(), "face")
        for style in ("deck", "core", "face"):
            with self.subTest(style=style):
                with patch.object(config_manager, "load_api_keys",
                                  return_value={"hud_style": style}):
                    self.assertEqual(config_manager.get_hud_style(), style)

    def test_robot_paints_all_requested_states(self):
        image = QImage(360, 420, QImage.Format.Format_ARGB32)
        image.fill(QColor("#00060a"))
        painter = QPainter(image)
        robot = RobotCompanion()
        for state, speaking in (
            ("IDLE", False),
            ("LISTENING", False),
            ("THINKING", False),
            ("SPEAKING", True),
            ("HAPPY", False),
            ("ERROR", False),
        ):
            robot.step(1 / 60, 0.3, speaking=speaking, state=state,
                       v_open=0.7, v_level=0.3, v_seq=[(0.5, 0.6, 0.1)])
            robot.paint(painter, 180, 180, 72, QColor("#00d4ff"),
                        QColor("#ffb547"), QColor("#00060a"))
        painter.end()
        self.assertFalse(image.isNull())


if __name__ == "__main__":
    unittest.main()
