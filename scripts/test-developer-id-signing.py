"""Exercise the profile restrictions that previously prevented app launch."""

import base64
import copy
from datetime import datetime, timedelta
import hashlib
import unittest

from prepare_developer_id_signing import validate_profile
from resolve_developer_id_profile import BUNDLE, PROFILE_TYPE, resolve


class ProfileTests(unittest.TestCase):
    def setUp(self):
        self.now = datetime(2026, 11, 8)
        self.team = "EXAMPLETEAM"
        self.bundle = "com.example.app"
        self.certificate = b"synthetic signing certificate"
        self.fingerprint = hashlib.sha1(self.certificate).hexdigest()
        self.requested = {"com.apple.developer.ubiquity-kvstore-identifier": self.team + "." + self.bundle,
                          "com.apple.security.app-sandbox": True}
        self.profile = {"Platform": ["OSX"], "ProvisionsAllDevices": True,
                        "ExpirationDate": self.now + timedelta(days=1), "TeamIdentifier": [self.team],
                        "DeveloperCertificates": [self.certificate],
                        "Entitlements": {"com.apple.application-identifier": self.team + "." + self.bundle,
                                         "com.apple.developer.ubiquity-kvstore-identifier": self.team + ".*"}}

    def validate(self, profile=None, fingerprint=None):
        return validate_profile(profile or self.profile, self.requested, self.bundle, self.team,
                                fingerprint or self.fingerprint, self.now)

    def test_matching_profile_expands_application_and_team_identifiers(self):
        result = self.validate()
        self.assertEqual(result["com.apple.application-identifier"], self.team + "." + self.bundle)
        self.assertEqual(result["com.apple.developer.team-identifier"], self.team)
        self.assertTrue(result["com.apple.security.app-sandbox"])

    def test_development_profile_is_rejected(self):
        self.profile["ProvisionsAllDevices"] = False
        self.profile["ProvisionedDevices"] = ["synthetic-mac"]
        with self.assertRaisesRegex(ValueError, "development profile"):
            self.validate()

    def test_expired_profile_is_rejected(self):
        self.profile["ExpirationDate"] = self.now
        with self.assertRaisesRegex(ValueError, "expired"):
            self.validate()

    def test_wrong_team_is_rejected(self):
        self.profile["TeamIdentifier"] = ["OTHERTEAM"]
        with self.assertRaisesRegex(ValueError, "different team"):
            self.validate()

    def test_wrong_app_is_rejected(self):
        self.profile["Entitlements"]["com.apple.application-identifier"] = self.team + ".com.other.app"
        with self.assertRaisesRegex(ValueError, "application identifier"):
            self.validate()

    def test_wrong_certificate_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "signing certificate"):
            self.validate(fingerprint="0" * 40)

    def test_missing_icloud_permission_is_rejected(self):
        self.profile["Entitlements"].pop("com.apple.developer.ubiquity-kvstore-identifier")
        with self.assertRaisesRegex(ValueError, "ubiquity-kvstore"):
            self.validate()

    def test_debugging_permission_is_rejected(self):
        self.profile["Entitlements"]["get-task-allow"] = True
        with self.assertRaisesRegex(ValueError, "debugging"):
            self.validate()

    def test_does_not_modify_requested_entitlements(self):
        original = copy.deepcopy(self.requested)
        self.validate()
        self.assertEqual(self.requested, original)


class ProfileResolutionTests(unittest.TestCase):
    def setUp(self):
        self.certificate = b"test"
        self.fingerprint = hashlib.sha1(self.certificate).hexdigest().upper()
        self.profile = {"attributes": {"profileState": "ACTIVE", "profileType": PROFILE_TYPE,
                                      "name": "PadBuddy Developer ID " + self.fingerprint[:12],
                                      "profileContent": base64.b64encode(b"profile").decode()}}
        self.created = None

    def request(self, resource, filters=None, payload=None):
        if resource == "bundleIds":
            self.assertEqual(filters["identifier"], BUNDLE)
            return [{"id": "app", "attributes": {"identifier": BUNDLE}}]
        if resource == "certificates":
            return [{"id": "cert", "attributes": {
                "certificateContent": base64.b64encode(self.certificate).decode()}}]
        self.assertEqual(resource, "profiles")
        if payload is None:
            return []
        self.created = payload
        return self.profile

    def test_reuse_matching_profile(self):
        def lookup(resource, filters):
            self.assertEqual(resource, "profiles")
            self.assertEqual(filters["profileType"], "MAC_APP_DIRECT")
            return [self.profile]

        self.assertEqual(resolve(lookup, self.fingerprint), b"profile")

    def test_request_for_exact_identity_and_app(self):
        self.assertEqual(resolve(self.request, self.fingerprint), b"profile")
        self.assertEqual(self.created["relationships"], {
            "bundleId": {"data": {"type": "bundleIds", "id": "app"}},
            "certificates": {"data": [{"type": "certificates", "id": "cert"}]},
        })

    def test_missing_identity_makes_no_changes(self):
        with self.assertRaisesRegex(ValueError, "matching Developer ID"):
            resolve(self.request, "A" * 40)
        self.assertIsNone(self.created)

    def test_invalid_apple_response(self):
        self.profile["attributes"]["profileState"] = "INVALID"
        with self.assertRaisesRegex(ValueError, "active Developer ID"):
            resolve(self.request, self.fingerprint)


if __name__ == "__main__":
    unittest.main()
