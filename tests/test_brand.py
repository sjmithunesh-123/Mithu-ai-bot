import unittest

from core.brand import APP_NAME, assistant_name_or_default


class BrandTests(unittest.TestCase):
    def test_missing_and_legacy_names_use_the_product_brand(self):
        for value in (None, "", "JARVIS", "J.A.R.V.I.S"):
            with self.subTest(value=value):
                self.assertEqual(assistant_name_or_default(value), APP_NAME)

    def test_custom_assistant_names_are_preserved(self):
        self.assertEqual(assistant_name_or_default("Astra"), "Astra")


if __name__ == "__main__":
    unittest.main()
