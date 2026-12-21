# SPDX-License-Identifier: MPL-2.0
"""Exercise the release preflight without changing tags or app files."""
import json
import plistlib
import unittest
from unittest.mock import patch

import check_release as release


class ReleaseChecks(unittest.TestCase):
    def test_bundled_history(self):
        self.assertEqual(release.check_release(), release.config_version())

    def test_history_order_and_content(self):
        recent = {"version": "0.10.0", "changes": ["New feature"]}
        older = {"version": "0.9.0", "changes": ["Earlier feature"]}
        release.validate_history("0.10.0", [recent, older])
        for invalid in ([], [older], [recent, recent], [recent, older, recent],
                        [recent, {"version": "bad", "changes": ["Note"]}],
                        [dict(recent, changes=[])], [dict(recent, changes=[" "])],
                        [dict(recent, changes=["Note", "Note"])]):
            with self.subTest(invalid=invalid), self.assertRaises(SystemExit):
                release.validate_history("0.10.0", invalid)

    def test_mismatched_plists(self):
        with patch.object(release, "git", side_effect=[
            plistlib.dumps({"CFBundleShortVersionString": v}) for v in ("1.0.0", "1.0.1")
        ]), self.assertRaises(SystemExit):
            release.config_version("main")

    def test_rechecking_proposal_and_version_collisions(self):
        history = [{"version": "0.10.0", "changes": ["New feature"]}]
        with patch.object(release, "CHANGELOG") as source, \
                patch.object(release, "config_version") as config, \
                patch.object(release, "git") as tags:
            source.read_text.return_value = json.dumps(history)
            config.side_effect = lambda ref=None: "0.9.0" if ref else "0.10.0"
            tags.return_value = b"v0.9.0\n"
            for _ in range(2):
                self.assertEqual(release.check_release("main"), "0.10.0")
            tags.return_value = b"v0.10.0\n"
            self.assertRaises(SystemExit, release.check_release, "main")
            tags.return_value = b""
            config.side_effect = None
            config.return_value = "0.10.0"
            self.assertRaises(SystemExit, release.check_release, "main")


if __name__ == "__main__":
    unittest.main()
