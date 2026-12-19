# SPDX-License-Identifier: MPL-2.0
"""Exercise release policy with synthetic profiles, without accessing keychains."""
import datetime
import os
import unittest
from unittest.mock import patch

import signing


def profile(mac):
    grants = {
        signing.TEAM: "EXAMPLE",
        signing.ICLOUD + "services": ["CloudKit"],
        signing.ICLOUD + "container-identifiers": [signing.CONTAINER],
    }
    values = {
        "ApplicationIdentifierPrefix": ["EXAMPLE"],
        "TeamIdentifier": ["EXAMPLE"],
        "ExpirationDate": datetime.datetime(2099, 1, 1),
        "Entitlements": grants,
    }
    if mac:
        grants["com.apple.application-identifier"] = "EXAMPLE.example.budgetpuffin"
        values["ProvisionsAllDevices"] = True
    else:
        grants["application-identifier"] = "EXAMPLE.example.budgetpuffin"
        values["ProvisionedDevices"] = ["test"]
    return values


class ReleaseTests(unittest.TestCase):
    def test_credentials(self):
        with patch.dict(os.environ, {}, clear=True):
            self.assertEqual(signing.configuration(), {})
            os.environ["MAC_PROFILE_BASE64"] = "dummy"
            self.assertRaises(SystemExit, signing.configuration)
            ios = {"IOS_P12_BASE64": "a", "IOS_P12_PASSWORD": "b", "IOS_PROFILE_BASE64": "c"}
            os.environ.update(ios)
            self.assertRaises(SystemExit, signing.configuration)
            os.environ.update(ios, ALLOW_IPA="true")
            self.assertEqual(list(signing.configuration()), ["device"])
            self.assertFalse(set(ios).intersection(os.environ))

    def test_production_entitlements(self):
        for mac in (False, True):
            claims = signing.entitlements(profile(mac), "example.budgetpuffin", mac)
            self.assertEqual(claims[signing.ICLOUD + "container-environment"], "Production")
            self.assertEqual(claims.get("com.apple.security.network.client", False), mac)
            self.assertNotIn("get-task-allow", claims)

    def test_invalid_profiles(self):
        for mac in (False, True):
            values = profile(mac)
            self.assertRaises(SystemExit, signing.entitlements, values, "other.app", mac)
            values["Entitlements"][signing.ICLOUD + "container-identifiers"] = ["other.container"]
            self.assertRaises(SystemExit, signing.entitlements, values, "example.budgetpuffin", mac)
            for key, invalid in (("ExpirationDate", datetime.datetime(2000, 1, 1)),
                                 ("ProvisionsAllDevices" if mac else "ProvisionedDevices", False)):
                values = profile(mac)
                values[key] = invalid
                self.assertRaises(SystemExit, signing.entitlements, values, "example.budgetpuffin", mac)


if __name__ == "__main__":
    unittest.main()
