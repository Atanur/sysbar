#!/usr/bin/env python3
"""The checker itself, with no app: python3 .hq/job-skills/settings-check/test_check.py"""
import json
import unittest
from pathlib import Path

import check

PAGES = {"a": ["Alpha title", "Alpha row"], "b": ["Beta title"]}
GOOD = {"a": ["Alpha title", "Alpha row"], "b": ["Beta title"]}


class Checker(unittest.TestCase):
    def test_good_pages_pass(self):
        self.assertEqual(check.check(PAGES, GOOD), [])

    def test_wrong_and_missing_pages_fail(self):
        self.assertEqual(len(check.check(PAGES, {"a": GOOD["b"], "b": []})), 2)

    def test_markers_that_match_two_pages_fail(self):
        self.assertEqual(check.ambiguous(PAGES, {"a": GOOD["a"], "b": GOOD["a"] + GOOD["b"]}), ["a also matches b"])

    def test_texts_stop_at_the_menu_bar(self):
        tree = '- AXStaticText = "Title"\n- [1] AXMenuBar\n  - AXMenuItem "Edit"'
        self.assertEqual(check.texts(tree), ["Title"])

    def test_each_page_has_two_markers(self):
        pages = json.loads((Path(check.__file__).parent / "pages.json").read_text())
        self.assertTrue(all(len(markers) == 2 for markers in pages.values()))


if __name__ == "__main__":
    unittest.main()
